/*
 * progress
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * A hairline of gold across the top of the window that fills as the reader
 * moves down the page. The stylesheet draws it from a single custom property,
 * and this only writes that property: no element is created and nothing is
 * measured twice.
 *
 * The measurement happens in the scroll handler rather than in an animation
 * frame it schedules. Reading one number and writing one property is cheaper
 * than the frame it would wait for, and the value is right the first time the
 * reader looks at it.
 */
export function initProgress(): void {
    const bar = document.querySelector("[data-jfw-progress]");
    if (!bar) return;

    const root = document.documentElement;

    const paint = (): void => {
        const scrollable = root.scrollHeight - root.clientHeight;
        // A short page has nothing to report, so the line stays empty rather
        // than claiming to be complete.
        const ratio = scrollable > 0 ? root.scrollTop / scrollable : 0;
        const clamped = Math.min(1, Math.max(0, ratio));
        root.style.setProperty("--jfw-progress", clamped.toFixed(4));
    };

    window.addEventListener("scroll", paint, { passive: true });
    window.addEventListener("resize", paint, { passive: true });
    paint();
}
