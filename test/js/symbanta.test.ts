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
    DEFAULT_INTERVAL_MS,
    buildPayload,
    heartbeatInterval,
    type EventEnvironment,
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
