/*
 * motion
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * One question, asked wherever motion is about to be added: did the visitor
 * ask the operating system for less of it? Everything that moves reads this
 * instead of deciding for itself, so a visitor who asked once is answered the
 * same way by the theme, the reveal, the tagline and the easter egg.
 *
 * It is a function rather than a constant because a reader can change the
 * setting without reloading, and the next thing that moves should notice.
 */
export const prefersReducedMotion = (): boolean =>
    typeof window.matchMedia === "function"
    && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
