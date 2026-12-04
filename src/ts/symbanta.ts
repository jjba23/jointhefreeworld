/*
 * symbanta
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * First-party analytics: a page view, a heartbeat while the page stays
 * visible, and a visibility change. Each event carries the page's own URL,
 * the referrer, the browser's user-agent and language, the screen size, and a
 * session identifier generated in the tab and kept in sessionStorage.
 *
 * It is deliberately modest, and it fails silently: analytics must never be
 * the reason a reader's page misbehaves. The endpoint and the heartbeat come
 * from the script tag's attributes, so switching the whole thing off is
 * deleting the tag, and pointing it elsewhere needs no build.
 *
 * buildPayload and heartbeatInterval are plain functions because they are the
 * part worth stating in a test; initAnalytics is the wiring.
 */

export type EventName = "page-view" | "heartbeat" | "visibility-change";

export interface EventPayload {
    domain: string;
    name: EventName;
    sessionId: string;
    userAgent: string;
    url: string;
    referrer: string | null;
    screenWidth: number;
    screenHeight: number;
    language: string;
}

/** Where the page's own analytics lives, unless the tag says otherwise. */
export const DEFAULT_ENDPOINT = "https://api.symbanta.jointhefreeworld.org/v1/events/register";

/** How often a visible page says it is still being read. */
export const DEFAULT_INTERVAL_MS = 4000;

/** The session key, shared by every event of one tab. */
const SESSION_KEY = "symbanta_session_id";

/**
 * Return the heartbeat interval named by RAW, or the default.
 *
 * A tag can carry anything, so a value that is not a positive integer is not
 * allowed to become `NaN` and turn the interval into a busy loop.
 */
export const heartbeatInterval = (raw: string | null): number => {
    if (raw === null) return DEFAULT_INTERVAL_MS;
    const parsed = Number.parseInt(raw, 10);
    return Number.isNaN(parsed) || parsed <= 0 ? DEFAULT_INTERVAL_MS : parsed;
};

/** The state a payload is made of, gathered once. */
export interface EventEnvironment {
    domain: string;
    sessionId: string;
    userAgent: string;
    url: string;
    referrer: string | null;
    screenWidth: number;
    screenHeight: number;
    language: string;
}

/** Return the body one event sends. */
export const buildPayload = (name: EventName, env: EventEnvironment): EventPayload => ({
    domain: env.domain,
    name,
    sessionId: env.sessionId,
    userAgent: env.userAgent,
    url: env.url,
    referrer: env.referrer || null,
    screenWidth: env.screenWidth,
    screenHeight: env.screenHeight,
    language: env.language,
});

/** `crypto.randomUUID()` needs a secure context; this is the fallback. */
const generateUUID = (): string => {
    if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
        return crypto.randomUUID();
    }
    return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (char) => {
        const random = Math.random() * 16 | 0;
        const value = char === "x" ? random : (random & 0x3 | 0x8);
        return value.toString(16);
    });
};

/**
 * Return this tab's session identifier, creating it on first use.
 *
 * A browser that refuses storage -- Safari with cookies blocked, a page in a
 * partitioned frame -- throws on the read, so the id it throws for is this
 * page's own rather than the script's last line: the first event is worth more
 * than the id that would have named it.
 */
const sessionId = (): string => {
    const created = generateUUID();
    try {
        const stored = sessionStorage.getItem(SESSION_KEY);
        if (stored) return stored;
        sessionStorage.setItem(SESSION_KEY, created);
    } catch {
        // The id this page made is the one it reports with.
    }
    return created;
};

export function initAnalytics(): void {
    // The script runs as a module, so `document.currentScript` is null here;
    // the tag is found by what it loads instead.
    const scriptTag = document.querySelector<HTMLScriptElement>('script[src*="symbanta"]');
    const endpoint = scriptTag?.getAttribute("data-endpoint") || DEFAULT_ENDPOINT;
    const domain = scriptTag?.getAttribute("data-domain") || window.location.hostname;
    const interval = heartbeatInterval(scriptTag?.getAttribute("data-interval") ?? null);

    // Asked once per page rather than once per event: a refused storage read
    // would otherwise give every event an id of its own.
    const id = sessionId();

    const environment = (): EventEnvironment => ({
        domain,
        sessionId: id,
        userAgent: navigator.userAgent,
        url: window.location.href,
        referrer: document.referrer || null,
        screenWidth: window.screen.width,
        screenHeight: window.screen.height,
        language: navigator.language,
    });

    const sendEvent = (name: EventName): void => {
        try {
            const payload = buildPayload(name, environment());
            const blob = new Blob([JSON.stringify(payload)], { type: "application/json" });

            let queued = false;
            // sendBeacon survives a page that is going away, which is the
            // whole reason the last event is worth sending at all.
            if (typeof navigator.sendBeacon === "function") {
                queued = navigator.sendBeacon(endpoint, blob);
            }
            if (!queued && typeof fetch === "function") {
                fetch(endpoint, {
                    method: "POST",
                    headers: { "Content-Type": "application/json" },
                    body: JSON.stringify(payload),
                    keepalive: true,
                }).catch(() => {
                    // Fail silently.
                });
            }
        } catch (error) {
            // Analytics must never break the page it measures.
            console.warn("Symbanta analytics error:", error);
        }
    };

    sendEvent("page-view");

    window.setInterval(() => {
        if (document.visibilityState === "visible") sendEvent("heartbeat");
    }, interval);

    document.addEventListener("visibilitychange", () => {
        if (document.visibilityState === "hidden") sendEvent("visibility-change");
    });
}

/*
 * The tag is the switch: a page fetches this module and the module runs. Node
 * imports it too, for the values above, and has no `document` -- that absence,
 * not a browser check, is what the guard tests. Without this call the page
 * loads the file and the file says nothing at all.
 */
if (typeof document !== "undefined") initAnalytics();
