/*
 * search
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * The index is written by the build out of ./docs, so a search costs the
 * server one static file and never a walk of a directory. The file is fetched
 * the first time a reader types something — a reader who never searches never
 * downloads it — and the filtering happens here.
 *
 * Half of this file is arithmetic and text, and it is the half worth testing:
 * termsOf, scorePage, findPages, snippetOf, highlightSegments, metaLine and
 * resultLabel take plain values and return plain values. initSearch is the
 * other half, and it only moves those results into nodes.
 */

/** One page as the build writes it into `search.json`. */
export interface SearchPage {
    url: string;
    title: string;
    section?: string;
    date?: string;
    keywords: string[];
    text: string;
}

/** A page with the lowercase text the search is matched against. */
export interface IndexedPage extends SearchPage {
    haystack: string;
}

/** A run of text from a result, marked when it is a word the reader typed. */
export interface Segment {
    text: string;
    marked: boolean;
}

/** How many results a reader is shown at once. */
export const RESULT_LIMIT = 8;

/** How many characters of a page a result quotes. */
export const SNIPPET_LENGTH = 150;

/** Return the words of QUERY, lowercased, with the empty runs dropped. */
export const termsOf = (query: string): string[] =>
    query.toLowerCase().split(/\s+/).filter(Boolean);

const isString = (value: unknown): value is string => typeof value === "string";

const optionalString = (value: unknown): string | undefined =>
    isString(value) && value !== "" ? value : undefined;

/**
 * Return the records worth showing and index them for matching.
 *
 * The file comes over the network, so a record is checked before it is used:
 * one that is not an object, or that has no address, title or prose, is left
 * out rather than rendered as an empty result.
 */
export function indexPages(records: unknown): IndexedPage[] {
    if (!Array.isArray(records)) return [];
    const pages: IndexedPage[] = [];
    records.forEach((record: unknown) => {
        if (typeof record !== "object" || record === null) return;
        const candidate = record as Record<string, unknown>;
        const url = optionalString(candidate.url);
        const title = optionalString(candidate.title);
        const text = optionalString(candidate.text);
        if (url === undefined || title === undefined || text === undefined) return;
        const keywords = Array.isArray(candidate.keywords)
            ? candidate.keywords.filter(isString)
            : [];
        const page: SearchPage = {
            url,
            title,
            text,
            keywords,
            section: optionalString(candidate.section),
            date: optionalString(candidate.date),
        };
        pages.push({
            ...page,
            haystack: [page.title, page.section || "", keywords.join(" "), page.text]
                .join(" ")
                .toLowerCase(),
        });
    });
    return pages;
}

/**
 * Return the page's score for WORDS, or 0 when it matches none of them.
 *
 * The words the reader typed decide the order: a match in the title is worth
 * more than one in the keywords, which is worth more than the section, which
 * is worth more than the prose. A word that appears nowhere drops the page, so
 * a query of two words means both of them.
 */
export function scorePage(page: IndexedPage, words: string[]): number {
    if (words.length === 0) return 0;
    const title = page.title.toLowerCase();
    const keywords = page.keywords.join(" ").toLowerCase();
    const section = (page.section || "").toLowerCase();
    let total = 0;
    for (const word of words) {
        if (!page.haystack.includes(word)) return 0;
        if (title.includes(word)) total += 6;
        if (keywords.includes(word)) total += 4;
        if (section.includes(word)) total += 2;
        total += 1;
    }
    if (words.length > 1 && title.includes(words.join(" "))) total += 6;
    return total;
}

/** Return the pages that match QUERY, best first. */
export function findPages(pages: IndexedPage[], query: string): IndexedPage[] {
    const words = termsOf(query);
    if (words.length === 0) return [];
    return pages
        .map((page) => ({ page, score: scorePage(page, words) }))
        .filter((candidate) => candidate.score > 0)
        .sort((a, b) => b.score - a.score || (a.page.title < b.page.title ? -1 : 1))
        .map((candidate) => candidate.page);
}

/**
 * Return a quote around the first hit in PAGE, cut at a space so it reads like
 * a sentence rather than like a string that was chopped.
 */
export function snippetOf(page: SearchPage, words: string[]): string {
    const text = page.text;
    const lower = text.toLowerCase();
    let at = -1;
    words.forEach((word) => {
        const found = lower.indexOf(word);
        if (found >= 0 && (at < 0 || found < at)) at = found;
    });
    const start0 = at < 0 ? 0 : Math.max(0, at - Math.floor(SNIPPET_LENGTH / 3));
    let start = start0;
    let end = Math.min(text.length, start0 + SNIPPET_LENGTH);
    if (start > 0) {
        const space = text.indexOf(" ", start);
        if (space >= 0 && space < at) start = space + 1;
    }
    if (end < text.length) {
        const space = text.lastIndexOf(" ", end);
        if (space > at) end = space;
    }
    return (start > 0 ? "…" : "") + text.slice(start, end).trim()
        + (end < text.length ? "…" : "");
}

const escapePattern = (text: string): string => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

/**
 * Split TEXT into runs, marking the words the reader typed.
 *
 * The page's own text is never parsed as markup: the caller turns each run
 * into a text node or a `mark` element, which is what keeps a title holding a
 * tag from becoming one.
 */
export function highlightSegments(text: string, words: string[]): Segment[] {
    if (!text) return [];
    if (words.length === 0) return [{ text, marked: false }];
    const pattern = new RegExp("(" + words.map(escapePattern).join("|") + ")", "gi");
    const segments: Segment[] = [];
    let last = 0;
    let match = pattern.exec(text);
    while (match !== null) {
        if (match.index > last) {
            segments.push({ text: text.slice(last, match.index), marked: false });
        }
        segments.push({ text: match[0], marked: true });
        last = match.index + match[0].length;
        pattern.lastIndex = last;
        match = pattern.exec(text);
    }
    if (last < text.length) segments.push({ text: text.slice(last), marked: false });
    return segments;
}

/** Return the section and date a result shows under its title. */
export function metaLine(page: SearchPage): string {
    return [page.section || "", page.date || ""].filter(Boolean).join(" · ");
}

/**
 * Return the line that says how much the search found.
 *
 * A count that names only what fits would claim the index holds fewer pages
 * than it does, so a cut list says so.
 */
export function resultLabel(shown: number, total: number): string {
    if (total === 0) return "no page matches this search";
    if (total === 1) return "1 page";
    if (total > shown) return `showing ${shown} of ${total} pages`;
    return `${total} pages`;
}

/** Write TEXT into PARENT, with the matched words wrapped in `mark`. */
const appendHighlighted = (parent: Node, text: string, words: string[]): void => {
    highlightSegments(text, words).forEach((segment) => {
        if (!segment.marked) {
            parent.appendChild(document.createTextNode(segment.text));
            return;
        }
        const mark = document.createElement("mark");
        mark.textContent = segment.text;
        parent.appendChild(mark);
    });
};

const clear = (node: Node): void => {
    while (node.firstChild) node.removeChild(node.firstChild);
};

/** A result as one link: the title, the line under it, and the quote. */
const resultNode = (page: SearchPage, words: string[]): HTMLLIElement => {
    const item = document.createElement("li");
    const link = document.createElement("a");
    link.className = "site-search-result";
    link.href = page.url;

    const title = document.createElement("span");
    title.className = "site-search-result-title";
    appendHighlighted(title, page.title, words);

    const meta = document.createElement("span");
    meta.className = "site-search-result-meta";
    meta.textContent = metaLine(page);

    const text = document.createElement("span");
    text.className = "site-search-result-text";
    appendHighlighted(text, snippetOf(page, words), words);

    link.appendChild(title);
    if (meta.textContent) link.appendChild(meta);
    link.appendChild(text);
    item.appendChild(link);
    return item;
};

interface SearchWidget {
    form: HTMLFormElement;
    input: HTMLInputElement;
    panel: HTMLElement;
    status: HTMLElement;
    list: HTMLUListElement;
    indexUrl: string;
}

const widgetFrom = (root: Element): SearchWidget | null => {
    const form = root.querySelector("form");
    const input = root.querySelector("[data-jfw-search-input]");
    const panel = root.querySelector<HTMLElement>("[data-jfw-search-results]");
    const status = root.querySelector<HTMLElement>("[data-jfw-search-status]");
    const list = root.querySelector<HTMLUListElement>("[data-jfw-search-list]");
    if (!(form instanceof HTMLFormElement)
        || !(input instanceof HTMLInputElement)
        || !panel || !status || !list) {
        return null;
    }
    return {
        form,
        input,
        panel,
        status,
        list,
        indexUrl: root.getAttribute("data-jfw-index") || "/search.json",
    };
};

export function initSearch(): void {
    const root = document.querySelector("[data-jfw-search]");
    if (!root) return;
    const widget = widgetFrom(root);
    if (!widget) return;
    const { form, input, panel, status, list } = widget;

    /** Null until fetched; then the pages, indexed for matching. */
    let pages: IndexedPage[] | null = null;
    let pending: Promise<void> | null = null;
    let failed = false;

    const load = (): Promise<void> => {
        if (pages !== null) return Promise.resolve();
        if (pending) return pending;
        pending = fetch(widget.indexUrl)
            .then((response) => (response.ok ? response.json() : Promise.reject(new Error("index"))))
            .then((data: unknown) => {
                pages = indexPages(data);
            })
            .catch(() => {
                failed = true;
                pages = [];
            });
        return pending;
    };

    const setOpen = (isOpen: boolean): void => {
        panel.hidden = !isOpen;
    };

    const render = (results: IndexedPage[], words: string[], total: number): void => {
        clear(list);
        results.forEach((page) => list.appendChild(resultNode(page, words)));
        status.textContent = resultLabel(results.length, total);
        setOpen(true);
    };

    const update = (): void => {
        const query = input.value;
        if (query.trim() === "") {
            setOpen(false);
            clear(list);
            status.textContent = "";
            return;
        }
        if (failed) {
            status.textContent = "the search index could not be loaded";
            setOpen(true);
            return;
        }
        if (pages === null) {
            status.textContent = "searching…";
            setOpen(true);
            void load().then(() => {
                if (input.value === query) update();
            });
            return;
        }
        const matches = findPages(pages, query);
        render(matches.slice(0, RESULT_LIMIT), termsOf(query), matches.length);
    };

    input.addEventListener("input", update);

    form.addEventListener("submit", (event) => {
        // There is no server to submit to: the first result is the answer a
        // reader who presses Enter is asking for.
        event.preventDefault();
        const first = list.querySelector("a");
        if (first instanceof HTMLAnchorElement) window.location.assign(first.href);
    });

    input.addEventListener("keydown", (event) => {
        if (event.key === "Escape") {
            setOpen(false);
            return;
        }
        if (event.key !== "ArrowDown" || panel.hidden) return;
        const first = list.querySelector<HTMLElement>("a");
        if (first) {
            event.preventDefault();
            first.focus();
        }
    });

    list.addEventListener("keydown", (event) => {
        const target = event.target;
        if (!(target instanceof HTMLAnchorElement)) return;
        const links = Array.from(list.querySelectorAll<HTMLAnchorElement>("a"));
        const index = links.indexOf(target);
        if (event.key === "Escape") {
            setOpen(false);
            input.focus();
        } else if (event.key === "ArrowDown" && index >= 0 && index < links.length - 1) {
            const next = links[index + 1];
            if (!next) return;
            event.preventDefault();
            next.focus();
        } else if (event.key === "ArrowUp") {
            event.preventDefault();
            if (index <= 0) {
                input.focus();
            } else {
                links[index - 1]?.focus();
            }
        }
    });

    document.addEventListener("click", (event) => {
        if (panel.hidden) return;
        const target = event.target;
        if (target instanceof Node && root.contains(target)) return;
        setOpen(false);
    });
}
