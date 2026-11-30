/*
 * repl.ts
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * The page around the free world REPL: the half that needs a document.
 *
 * The reader, the evaluator and the reference live in repl-core.ts; this
 * file finds the markup, hands the interpreter a port to print to, builds
 * the expandable reference and keeps the prompt, the history and the `,'
 * commands. Loaded as a module, so the document is already parsed here.
 */

import {
    GUILE_VERSION,
    IncompleteInput,
    REFERENCE,
    beginEvaluation,
    createGlobalEnv,
    describeError,
    evaluateSource,
    run
} from "./repl-core.js";
import type { Context, Port } from "./repl-core.js";

/* ------------------------------------------------------------------ */
/* 10. The page: a port, the reference, the read-eval-print loop      */
/* ------------------------------------------------------------------ */

/** Guile's prompt shape, with the free world as the module. */
const PROMPT = "scheme@(free-world)> ";
/** What it looks like while a form is still open. */
const CONTINUATION = "...> ";

/**
 * The port the interpreter prints to: one DOM node per output line.
 * Value lines are numbered the way Guile numbers them ($1 = 3).
 * @param output
 */
const createDomPort = (output: HTMLElement): Port => {
    const MAX_LINES = 240;
    let line: HTMLElement | null = null;
    let values = 0;

    const trim = (): void => {
        while (output.childElementCount > MAX_LINES) {
            const first = output.firstElementChild;
            if (first === null) return;
            output.removeChild(first);
        }
    };

    const put = (kind: string, text: string): void => {
        if (!line) {
            const element = document.createElement("div");
            element.className = "jfw-repl-line jfw-repl-" + kind;
            output.appendChild(element);
            line = element;
            trim();
        }
        line.textContent += text;
        output.scrollTop = output.scrollHeight;
    };

    const endLine = (): void => {
        line = null;
    };

    return {
        write: (text) => put("text", text),
        newline: endLine,
        value: (text) => {
            values += 1;
            put("value", "$" + values + " = " + text);
            endLine();
        },
        meta: (text) => {
            put("meta", "; " + text);
            endLine();
        },
        error: (text) => {
            put("error", "; error: " + text);
            endLine();
        },
        echo: (text) => {
            put("echo", text);
            endLine();
        },
        clear: () => {
            output.textContent = "";
            line = null;
            // The transcript is gone, so the value counter starts over.
            values = 0;
        }
    };
};

/**
 * Fill the expandable reference from REFERENCE itself, so the panel and
 * the interpreter can never describe different things.
 * @param body
 * @param insert
 */
const buildReference = (body: HTMLElement, insert: (example: string) => void): void => {
    body.textContent = "";
    REFERENCE.forEach((entry) => {
        const section = document.createElement("section");
        section.className = "jfw-ref-group";
        const title = document.createElement("h3");
        title.className = "jfw-ref-group-title";
        title.textContent = entry.title;
        const list = document.createElement("ul");
        list.className = "jfw-ref-list";
        entry.entries.forEach((item) => {
            const element = document.createElement("li");
            const button = document.createElement("button");
            button.type = "button";
            button.className = "jfw-ref-item";
            const usage = document.createElement("code");
            usage.className = "jfw-ref-usage";
            usage.textContent = item.usage;
            const doc = document.createElement("span");
            doc.className = "jfw-ref-doc";
            doc.textContent = item.doc;
            if (item.example) {
                button.setAttribute("data-jfw-ref-example", item.example);
                button.title = "Insert " + item.example;
            } else {
                button.disabled = true;
            }
            button.append(usage, doc);
            element.appendChild(button);
            list.appendChild(element);
        });
        section.append(title, list);
        body.appendChild(section);
    });
    body.addEventListener("click", (event) => {
        const target = event.target;
        if (!(target instanceof Element)) return;
        const button = target.closest("[data-jfw-ref-example]");
        if (!button) return;
        insert(button.getAttribute("data-jfw-ref-example") || "");
    });
};

const HELP_LINES = [
    "Help Commands [abbrev]:",
    "",
    " ,help                  [,h] - Show this help.",
    " ,ref                   [,r] - Expand the procedure reference below.",
    " ,version               [,v] - Show the emulated Guile version.",
    " ,clear                 [,c] - Clear the transcript.",
    " ,show [w | c]                - Warranty, and copying conditions.",
    " ,quit                  [,q] - Leave the REPL.",
    "",
    "Expressions: press RET to evaluate one. An unclosed `(' keeps reading on",
    "the next line, and the arrow keys walk back through what you typed."
];

const WARRANTY_LINES = [
    "THERE IS NO WARRANTY FOR THIS EMULATION, TO THE EXTENT PERMITTED BY",
    "APPLICABLE LAW.",
    "",
    "This page is free software under the MIT License; the real GNU Guile is",
    "under the GNU LGPL v3 or newer. The texts:",
    "  <https://opensource.org/license/mit>",
    "  <https://www.gnu.org/licenses/lgpl-3.0.html>"
];

const COPYING_LINES = [
    "You may use, copy, modify and redistribute this page under the terms of",
    "the MIT License: the copyright notice and this permission notice travel",
    "with every copy or substantial portion of the page.",
    "",
    "Source: <https://codeberg.org/jjba23/jointhefreeworld>"
];

/**
 * Turn one .jfw-repl section into a live REPL.
 * @param section
 */
const wireRepl = (section: Element): void => {
    const form = section.querySelector(".jfw-repl-form");
    const input = section.querySelector(".jfw-repl-input");
    const output = section.querySelector(".jfw-repl-output");
    const label = section.querySelector(".jfw-repl-label");
    const details = section.querySelector("[data-jfw-repl-reference]");
    const referenceBody = section.querySelector("[data-jfw-repl-reference-body]");
    if (!(form instanceof HTMLFormElement) || !(input instanceof HTMLInputElement)) return;
    if (!(output instanceof HTMLElement) || !(label instanceof HTMLElement)) return;

    const port = createDomPort(output);
    const openReference = (): void => {
        if (details instanceof HTMLDetailsElement) details.open = true;
    };
    const ctx: Context = { port, openReference };
    const env = createGlobalEnv(ctx);

    // The prose on the page states how many primitives there are; take
    // the number from the environment itself rather than from memory.
    section.querySelectorAll("[data-jfw-repl-count]").forEach((node) => {
        node.textContent = String(env.vars.size);
    });

    /* --- the reference: built once, and only when first opened ------ */

    let built = false;
    const ensureReference = (): void => {
        if (built || !(referenceBody instanceof HTMLElement)) return;
        built = true;
        buildReference(referenceBody, (example) => {
            input.value = example;
            input.focus();
            input.setSelectionRange(example.length, example.length);
        });
    };
    if (details instanceof HTMLDetailsElement) {
        details.addEventListener("toggle", () => {
            if (details.open) ensureReference();
        });
    }

    /* --- the transcript -------------------------------------------- */

    const writeLines = (lines: string[]): void => {
        lines.forEach((text) => port.write(text + "\n"));
    };
    writeLines([
        "GNU Guile " + GUILE_VERSION + " — emulated in your browser by static/js/repl.js",
        "Copyright (C) 1995-2024 Free Software Foundation, Inc.",
        "",
        "Guile comes with ABSOLUTELY NO WARRANTY; for details type `,show w'.",
        "",
        "Enter `,help' for help."
    ]);
    port.meta("a subset of Guile: no macros, no modules, no rationals, no ports");
    port.meta("an unclosed `(' keeps reading on the next line; the reference is below");

    /* --- reading, evaluating, printing ----------------------------- */

    let pending = "";
    const history: string[] = [];
    let cursor = 0;

    const setPrompt = (): void => {
        label.textContent = pending === "" ? PROMPT : CONTINUATION;
        label.classList.toggle("is-continuation", pending !== "");
    };

    const runMetaCommand = (source: string): void => {
        const parts = source.slice(1).trim().split(/\s+/);
        const name = parts[0];
        const argument = parts.slice(1).join(" ");
        if (name === "help" || name === "h") {
            writeLines(HELP_LINES);
            ensureReference();
            openReference();
            return;
        }
        if (name === "ref" || name === "r") {
            ensureReference();
            openReference();
            port.meta("the procedure reference is below the prompt");
            return;
        }
        if (name === "version" || name === "v") {
            port.value('"' + GUILE_VERSION + '"');
            return;
        }
        if (name === "clear" || name === "c") {
            port.clear();
            return;
        }
        if (name === "show") {
            writeLines(argument === "c" ? COPYING_LINES : WARRANTY_LINES);
            return;
        }
        if (name === "quit" || name === "q") {
            port.meta("there is no leaving the free world from here — closing the tab is your ,quit");
            return;
        }
        port.error("Unrecognized REPL command: ," + name + " — try ,help");
    };

    const submit = (source: string): void => {
        const reading = pending;
        if (source.trim() === "" && reading === "") return;
        const chunk = reading === "" ? source : reading + "\n" + source;
        port.echo((reading === "" ? PROMPT : CONTINUATION) + source);
        if (reading === "" && source.trim().charAt(0) === ",") {
            pending = "";
            setPrompt();
            runMetaCommand(source.trim());
            return;
        }
        beginEvaluation();
        try {
            evaluateSource(chunk, env, ctx);
            pending = "";
        } catch (error) {
            if (error instanceof IncompleteInput) {
                // Keep reading: the next line continues this form.
                pending = chunk;
                setPrompt();
                return;
            }
            pending = "";
            port.error(describeError(error));
        }
        setPrompt();
    };

    form.addEventListener("submit", (event) => {
        event.preventDefault();
        const source = input.value;
        if (source.trim() !== "") {
            history.push(source);
            cursor = history.length;
        }
        input.value = "";
        submit(source);
    });

    input.addEventListener("keydown", (event) => {
        if (event.key === "ArrowUp") {
            event.preventDefault();
            cursor = Math.max(0, cursor - 1);
            input.value = history[cursor] || "";
        } else if (event.key === "ArrowDown") {
            event.preventDefault();
            cursor = Math.min(history.length, cursor + 1);
            input.value = history[cursor] || "";
        }
    });

    section.querySelectorAll(".jfw-example").forEach((example) => {
        example.addEventListener("click", () => {
            submit(example.textContent || "");
            input.focus();
        });
    });

    setPrompt();
};

/* ------------------------------------------------------------------ */
/* 11. A handle for the console (and for tests)                       */
/* ------------------------------------------------------------------ */

/** One entry of the reference, without the code that implements it. */
interface ReferenceEntry {
    name: string;
    usage: string;
    doc: string;
    example: string | null;
    bound: boolean;
}

/** One heading of the reference, as `window.jfwGuile.reference()' shows it. */
interface ReferenceSummary {
    title: string;
    entries: ReferenceEntry[];
}

declare global {
    interface Window {
        jfwGuile: {
            version: string;
            reference: () => ReferenceSummary[];
            run: (source: string) => string;
        };
    }
}

document.querySelectorAll(".jfw-repl").forEach((section) => wireRepl(section));

/**
 * window.jfwGuile.run("(map 1+ '(1 2 3))") evaluates in a fresh
 * environment and returns what a terminal would have shown.
 */
window.jfwGuile = {
    version: GUILE_VERSION,
    reference: () => REFERENCE.map((entry) => ({
        title: entry.title,
        entries: entry.entries.map((item) => ({
            name: item.name,
            usage: item.usage,
            doc: item.doc,
            example: item.example || null,
            bound: Boolean(item.fn)
        }))
    })),
    run
};
