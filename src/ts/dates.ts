/*
 * dates
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * The build writes every date into a <time datetime="YYYY-MM-DD"> element
 * with the ISO day as its text, so a reader without a script sees a clean
 * date and a crawler sees the day it means. This rewrites those elements in
 * the reader's own locale; a value the script cannot parse keeps the text
 * the build gave it.
 */

/** Parse a YYYY-MM-DD day as a local calendar date, or null. */
export const parseIsoDate = (value: string): Date | null => {
    const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value.trim());
    if (!match) return null;
    const year = Number(match[1]);
    const month = Number(match[2]);
    const day = Number(match[3]);
    const date = new Date(year, month - 1, day);
    // Refuse days the calendar would roll over, such as 2025-02-30.
    if (date.getFullYear() !== year
        || date.getMonth() !== month - 1
        || date.getDate() !== day) {
        return null;
    }
    return date;
};

/**
 * Format ISO DAY for LOCALE, or null when DAY is not a date. LOCALE is the
 * browser's when it is omitted.
 */
export const formatDate = (value: string, locale?: string): string | null => {
    const date = parseIsoDate(value);
    if (!date) return null;
    return new Intl.DateTimeFormat(locale, {
        year: "numeric",
        month: "short",
        day: "numeric",
    }).format(date);
};

export function initDates(): void {
    const times = Array.from(document.querySelectorAll("time[datetime]"));
    times.forEach((time) => {
        const formatted = formatDate(time.getAttribute("datetime") || "");
        if (formatted) time.textContent = formatted;
    });
}
