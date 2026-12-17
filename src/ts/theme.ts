/*
 * theme
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * The theme chooser: light, dark, or follow the operating system.
 *
 * The three radios are the controls and the inline script in the page head has
 * already restored the stored choice before the first paint, so this file
 * only answers a click: write the attribute the stylesheet reads, remember the
 * choice, and keep the radios in step. The visible highlight is driven by CSS
 * from `data-theme`, which is why a page never flashes the wrong option.
 */

import { prefersReducedMotion } from "./motion.js";

/** Must match `theme-storage-key` in `src/jfw/site-config.scm`. */
export const THEME_STORAGE_KEY = "jfw-theme";

/** Added to `<html>` for the lifetime of a theme cross-fade, so the
 * stylesheet can give it a longer duration than a page navigation. */
const TRANSITION_CLASS = "theme-transition";

export type ThemeChoice = "light" | "dark" | "system";

/** Return non-nil when VALUE is one of the three choices.
 *
 * The stored value comes from localStorage, which is to say from anybody: a
 * value this file did not write is treated as "no choice" rather than passed
 * to the stylesheet. */
export const isThemeChoice = (value: string | null): value is ThemeChoice =>
    value === "light" || value === "dark" || value === "system";

export function initTheme(): void {
    const root = document.documentElement;
    const group = document.querySelector("[data-jfw-theme-toggle]");
    if (!group) return;

    const inputs = Array.from(group.querySelectorAll(".theme-toggle-input"))
        .filter((element): element is HTMLInputElement => element instanceof HTMLInputElement);
    if (inputs.length === 0) return;

    /** The visitor's explicit choice, or "system" when none was made. */
    const currentChoice = (): ThemeChoice => {
        const stored = root.getAttribute("data-theme");
        return isThemeChoice(stored) ? stored : "system";
    };

    const syncInputs = (): void => {
        const choice = currentChoice();
        inputs.forEach((input) => {
            input.checked = input.value === choice;
        });
    };

    const storeChoice = (choice: ThemeChoice): void => {
        try {
            if (choice === "system") {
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
        if (choice === "system") {
            root.removeAttribute("data-theme");
        } else {
            root.setAttribute("data-theme", choice);
        }
        storeChoice(choice);
        syncInputs();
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

    inputs.forEach((input) => {
        input.addEventListener("change", () => {
            const choice = input.value;
            if (input.checked && isThemeChoice(choice)) applyWithCrossFade(choice);
        });
    });

    syncInputs();
}
