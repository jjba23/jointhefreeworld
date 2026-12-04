/*
 * symbanta.test.ts — what the analytics client sends
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 *
 * The endpoint, the tab and the visibility listener are wiring; the interval
 * and the body are values, and these are the two places a mistake is silent
 * rather than visible.
 */

import { describe, it } from "node:test";
import assert from "node:assert/strict";

import {
    DEFAULT_ENDPOINT,
    DEFAULT_INTERVAL_MS,
    buildPayload,
    heartbeatInterval,
    initAnalytics,
    type EventEnvironment,
    type EventPayload,
} from "../../src/ts/symbanta.js";

describe("heartbeatInterval", () => {
    it("uses the tag's value when it is a positive whole number", () => {
        assert.equal(heartbeatInterval("5000"), 5000);
        assert.equal(heartbeatInterval("1"), 1);
    });

    it("falls back rather than turning a bad value into a busy loop", () => {
        for (const raw of [null, "", "0", "-1", "abc", "NaN"]) {
            assert.equal(heartbeatInterval(raw), DEFAULT_INTERVAL_MS);
        }
    });
});

describe("buildPayload", () => {
    const environment: EventEnvironment = {
        domain: "jointhefreeworld.org",
        sessionId: "session",
        userAgent: "agent",
        url: "https://jointhefreeworld.org/blog/",
        referrer: "https://example.org/",
        screenWidth: 1440,
        screenHeight: 900,
        language: "nl-NL",
    };

    it("carries the event's name and the page it happened on", () => {
        assert.deepEqual(buildPayload("page-view", environment), {
            domain: "jointhefreeworld.org",
            name: "page-view",
            sessionId: "session",
            userAgent: "agent",
            url: "https://jointhefreeworld.org/blog/",
            referrer: "https://example.org/",
            screenWidth: 1440,
            screenHeight: 900,
            language: "nl-NL",
        });
    });

    it("sends nothing rather than an empty referrer", () => {
        assert.equal(buildPayload("heartbeat", { ...environment, referrer: "" }).referrer, null);
    });
});

/* ------------------------------------------------------------------ */
/* The page the module runs on                                        */
/* ------------------------------------------------------------------ */

/*
 * `node --test` has no page, so one is faked here: the handful of globals the
 * module reads, small enough that each field is visible in the stub. The
 * beacon path is left out on purpose -- `fetch` carries a body a test can read
 * without waiting on a Blob.
 *
 * The module arrives twice: inlined into this bundle, where its top-level code
 * runs with no page (which is why it has to stay quiet), and as the file the
 * browser would fetch, imported at run time so the page's globals exist before
 * its first line runs.
 */

const PAGE_MODULE = new URL("./symbanta.js", import.meta.url).href;

interface Page {
    sent: EventPayload[];
    intervals: number[];
    beat: () => void;
    hide: () => void;
}

const installPage = (options: { refusesStorage?: boolean } = {}): { page: Page; restore: () => void } => {
    const sent: EventPayload[] = [];
    const intervals: number[] = [];
    const storage = new Map<string, string>();
    const onVisibilityChange: Array<() => void> = [];
    let beat = (): void => {};

    /*
     * Safari with cookies blocked, and a page in a partitioned frame, hand a
     * script a `sessionStorage` whose every method throws. That is a page a
     * reader is on, so it is a page the client has to survive.
     */
    const refuse = (): never => {
        throw new Error("SecurityError: storage is not available");
    };

    const globals = {
        document: {
            visibilityState: "visible" as DocumentVisibilityState,
            referrer: "https://example.org/",
            querySelector: () => null,
            addEventListener: (name: string, listener: () => void): void => {
                if (name === "visibilitychange") onVisibilityChange.push(listener);
            },
        },
        window: {
            location: {
                hostname: "jointhefreeworld.org",
                href: "https://jointhefreeworld.org/blog/",
            },
            screen: { width: 1440, height: 900 },
            setInterval: (callback: () => void, ms: number): number => {
                beat = callback;
                intervals.push(ms);
                return intervals.length;
            },
        },
        navigator: { userAgent: "agent", language: "nl-NL" },
        sessionStorage: options.refusesStorage
            ? { getItem: refuse, setItem: refuse }
            : {
                getItem: (key: string): string | null => storage.get(key) ?? null,
                setItem: (key: string, value: string): void => {
                    storage.set(key, value);
                },
            },
        fetch: (url: string, init: { body: string }): Promise<void> => {
            assert.equal(url, DEFAULT_ENDPOINT);
            sent.push(JSON.parse(init.body) as EventPayload);
            return Promise.resolve();
        },
    };

    const stashed = Object.entries(globals).map(([name, value]) => {
        const descriptor = Object.getOwnPropertyDescriptor(globalThis, name);
        Object.defineProperty(globalThis, name, { value, configurable: true, writable: true });
        return [name, descriptor] as const;
    });

    return {
        page: {
            sent,
            intervals,
            beat: () => beat(),
            hide: (): void => {
                globals.document.visibilityState = "hidden";
                for (const listener of onVisibilityChange) listener();
            },
        },
        restore: (): void => {
            for (const [name, descriptor] of stashed) {
                if (descriptor) Object.defineProperty(globalThis, name, descriptor);
                else Reflect.deleteProperty(globalThis, name);
            }
        },
    };
};

describe("initAnalytics", () => {
    it("sends a page view as soon as the page's script tag loads it", async (t) => {
        const { page, restore } = installPage();
        t.after(restore);

        await import(PAGE_MODULE);

        assert.deepEqual(page.sent.map((event) => event.name), ["page-view"]);
    });

    it("sends a heartbeat on every beat while the page stays visible", (t) => {
        const { page, restore } = installPage();
        t.after(restore);

        initAnalytics();
        page.beat();
        page.beat();

        assert.deepEqual(page.sent.map((event) => event.name),
                         ["page-view", "heartbeat", "heartbeat"]);
        assert.deepEqual(page.intervals, [DEFAULT_INTERVAL_MS]);
    });

    it("keeps quiet while the page is hidden, and says so once when it hides", (t) => {
        const { page, restore } = installPage();
        t.after(restore);

        initAnalytics();
        page.hide();
        page.beat();

        assert.deepEqual(page.sent.map((event) => event.name),
                         ["page-view", "visibility-change"]);
    });

    it("still reports when the browser refuses storage", (t) => {
        const { page, restore } = installPage({ refusesStorage: true });
        t.after(restore);

        initAnalytics();
        page.beat();

        assert.deepEqual(page.sent.map((event) => event.name), ["page-view", "heartbeat"]);
        // One id for the page, not one per event: a refused read must not turn
        // every event into a visitor of its own.
        assert.equal(new Set(page.sent.map((event) => event.sessionId)).size, 1);
    });
});
