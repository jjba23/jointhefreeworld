/*
 * theme
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * The theme chooser: the site's own gold pair, the Modus family, or follow
 * the operating system.
 *
 * The select is the control and the inline script in the page head has
 * already restored the stored choice before the first paint, so this file
 * only answers a change: write the attribute the stylesheet reads, remember
 * the choice, and keep the browser's theme-color in step. The visible palette
 * is driven by CSS from `data-theme`, which is why a page never flashes the
 * wrong option.
 */

import { prefersReducedMotion } from "./motion.js";

/** Must match `theme-storage-key` in `src/jfw/site-config.scm`. */
export const THEME_STORAGE_KEY = "jfw-theme";

/** Must match the ids in the `themes` setting of `src/jfw/site-config.scm`. */
export const THEME_CHOICES = [
    "system",
    "light",
    "dark",
    "modus-operandi",
    "modus-operandi-tinted",
    "modus-operandi-deuteranopia",
    "modus-operandi-tritanopia",
    "modus-vivendi",
    "modus-vivendi-tinted",
    "modus-vivendi-deuteranopia",
    "modus-vivendi-tritanopia",
] as const;

export type ThemeChoice = (typeof THEME_CHOICES)[number];

/** The choice that follows the operating system with the gold pair. */
export const SYSTEM_CHOICE: ThemeChoice = "system";

/** Added to `<html>` for the lifetime of a theme cross-fade, so the
 * stylesheet can give it a longer duration than a page navigation. */
const TRANSITION_CLASS = "theme-transition";

/** Return non-nil when VALUE is one of the choices the page offers.
 *
 * The stored value comes from localStorage, which is to say from anybody: a
 * value this file did not write is treated as "no choice" rather than passed
 * to the stylesheet. */
export const isThemeChoice = (value: string | null): value is ThemeChoice =>
    value !== null && (THEME_CHOICES as readonly string[]).includes(value);

/** Keep the browser's chrome colour on the palette the page is painted in. */
const syncThemeColor = (): void => {
    try {
        const color = getComputedStyle(document.documentElement)
            .getPropertyValue("--color-page-base")
            .trim();
        if (!color) return;
        document.querySelectorAll('meta[name="theme-color"]').forEach((meta) => {
            meta.setAttribute("content", color);
        });
    } catch {
        // The meta is a comfort; a failure here must never keep a theme from
        // being applied.
    }
};

export function initTheme(): void {
    const root = document.documentElement;
    const group = document.querySelector("[data-jfw-theme-toggle]");
    if (!group) return;
    const select = group.querySelector("[data-jfw-theme-select]");
    if (!(select instanceof HTMLSelectElement)) return;

    /** The visitor's explicit choice, or "system" when none was made. */
    const currentChoice = (): ThemeChoice => {
        const stored = root.getAttribute("data-theme");
        return isThemeChoice(stored) ? stored : SYSTEM_CHOICE;
    };

    const syncSelect = (): void => {
        select.value = currentChoice();
    };

    const storeChoice = (choice: ThemeChoice): void => {
        try {
            if (choice === SYSTEM_CHOICE) {
                localStorage.removeItem(THEME_STORAGE_KEY);
            } else {
                localStorage.setItem(THEME_STORAGE_KEY, choice);
            }
        } catch {
            // Private windows can make localStorage unavailable; the choice
            // still applies for the current page view.
        }
    };

    const applyChoice = (choice: ThemeChoice): void => {
        // "system" means: drop the attribute and follow the OS again.
        if (choice === SYSTEM_CHOICE) {
            root.removeAttribute("data-theme");
        } else {
            root.setAttribute("data-theme", choice);
        }
        storeChoice(choice);
        syncSelect();
        syncThemeColor();
    };

    // Apply the choice inside a view transition so the palette cross-fades
    // instead of snapping. Browsers without the API, and visitors who ask for
    // reduced motion, simply get the change applied immediately.
    const applyWithCrossFade = (choice: ThemeChoice): void => {
        if (typeof document.startViewTransition !== "function" || prefersReducedMotion()) {
            applyChoice(choice);
            return;
        }
        try {
            root.classList.add(TRANSITION_CLASS);
            document.startViewTransition(() => applyChoice(choice)).finished
                .finally(() => root.classList.remove(TRANSITION_CLASS));
        } catch {
            // A failed transition must never leave the theme unapplied.
            root.classList.remove(TRANSITION_CLASS);
            applyChoice(choice);
        }
    };

    select.addEventListener("change", () => {
        const choice = select.value;
        if (isThemeChoice(choice)) applyWithCrossFade(choice);
    });

    // While "system" is chosen the OS can change preference under us; keep
    // the browser's chrome colour following the resolved palette.
    const scheme = window.matchMedia("(prefers-color-scheme: dark)");
    scheme.addEventListener?.("change", () => {
        if (currentChoice() === SYSTEM_CHOICE) syncThemeColor();
    });

    syncSelect();
    syncThemeColor();
}
