/*
 * copy
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * The build writes a copy button into the corner of every code block, so the
 * button is part of the page a reader receives and does not wait for a script
 * to appear. What is left here is the click: read the block beside the button,
 * put it on the clipboard and say so. The label is outside the block, so it
 * can never end up in what is copied.
 */

/** How long the button says "copied" before it says "copy" again. */
const COPIED_LABEL_MS = 1600;

/**
 * The clipboard API needs a secure context; a development server on plain
 * HTTP is not one, so a hidden textarea keeps the button working there.
 */
const legacyCopy = (text: string): Promise<void> => {
    const field = document.createElement("textarea");
    field.value = text;
    field.setAttribute("readonly", "true");
    field.style.position = "fixed";
    field.style.top = "-1000px";
    field.style.opacity = "0";
    document.body.appendChild(field);
    field.select();
    try {
        document.execCommand("copy");
    } catch {
        // Nothing to report: the button simply will not say "copied".
    }
    field.remove();
    return Promise.resolve();
};

/** Put TEXT on the clipboard, falling back to a selection copy. */
export const copyText = (text: string): Promise<void> => {
    if (navigator.clipboard && navigator.clipboard.writeText) {
        return navigator.clipboard.writeText(text).catch(() => legacyCopy(text));
    }
    return legacyCopy(text);
};

export function initCopyButtons(): void {
    const buttons = Array.from(document.querySelectorAll(".jfw-code .jfw-copy"));
    if (buttons.length === 0) return;

    buttons.forEach((button) => {
        const wrapper = button.closest(".jfw-code");
        const pre = wrapper ? wrapper.querySelector("pre") : null;
        if (!pre) return;
        const text = (pre.textContent || "").replace(/\s+$/, "");
        if (text.trim() === "") return;

        let reset = 0;
        button.addEventListener("click", () => {
            void copyText(text).then(() => {
                button.textContent = "copied";
                button.classList.add("is-copied");
                window.clearTimeout(reset);
                reset = window.setTimeout(() => {
                    button.textContent = "copy";
                    button.classList.remove("is-copied");
                }, COPIED_LABEL_MS);
            });
        });
    });
}
