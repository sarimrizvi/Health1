/**
 * csvHelper — pure-function CSV parsing + payload construction for
 * the ibLeadBulkUpload LWC. Extracted as a sibling module so Jest
 * tests can exercise the parser and payload-building logic without
 * navigating LWC's @track / @api encapsulation (see F-09 scaffold).
 *
 * Kept intentionally free of LightningElement imports, DOM refs, and
 * `this`-binding so every function is callable in isolation.
 */

export const ALL_HEADERS = ['FirstName', 'LastName', 'Company', 'Email', 'Phone', 'Country', 'Theme'];
export const REQUIRED_HEADERS = ['LastName', 'Company'];

/**
 * Header-normalisation key: lowercase + strip non-alphanumerics. Lets
 * "First Name", "FIRSTNAME", "first_name" all match the canonical
 * "FirstName". Introduced in S2-LMQ-03.1 after UAT hit silent
 * all-empty rows caused by case/whitespace mismatches.
 */
export function normaliseHeader(h) {
    return (h || '').toLowerCase().replace(/[^a-z0-9]/g, '');
}

/**
 * Parse a raw CSV string into parsedRows + parseError. Pure function;
 * no side effects. Returns `{ parsedRows, parseError }`.
 *
 * - Strips a leading UTF-8 BOM (Excel "Save As CSV UTF-8" trap).
 * - Splits on CRLF or LF.
 * - Case-insensitive header matching via `normaliseHeader`.
 * - Missing required headers surface as parseError; otherwise each
 *   data row is emitted with `rowIndex` (1-based), `isValid`, `issue`
 *   and one property per `ALL_HEADERS` entry (PascalCase key).
 */
export function parseCsv(text) {
    if (!text || typeof text !== 'string') {
        return { parsedRows: [], parseError: 'CSV file is empty.' };
    }
    if (text.charCodeAt(0) === 0xFEFF) {
        text = text.slice(1);
    }
    const lines = text.trim().split(/\r?\n/);
    if (lines.length < 2) {
        return { parsedRows: [], parseError: 'CSV must have a header row plus at least one data row.' };
    }
    const rawHeaders = lines[0].split(',').map((h) => h.trim());
    const headerIndex = {};
    ALL_HEADERS.forEach((canonical) => {
        const wanted = normaliseHeader(canonical);
        headerIndex[canonical] = rawHeaders.findIndex((h) => normaliseHeader(h) === wanted);
    });

    for (const required of REQUIRED_HEADERS) {
        if (headerIndex[required] < 0) {
            return { parsedRows: [], parseError: 'CSV header is missing required column: ' + required };
        }
    }

    const parsedRows = lines.slice(1).map((line, idx) => {
        const cells = line.split(',').map((c) => c.trim());
        const row = { rowIndex: idx + 1, isValid: true, issue: '' };
        ALL_HEADERS.forEach((h) => {
            const colIdx = headerIndex[h];
            row[h] = colIdx >= 0 ? (cells[colIdx] || '') : '';
        });
        if (!row.LastName || !row.Company) {
            row.isValid = false;
            row.issue = 'LastName and Company are required';
        }
        return row;
    });

    return { parsedRows, parseError: '' };
}

/**
 * Translate parsed rows (PascalCase keys) into the Apex JSON payload
 * (camelCase keys) expected by `IbLeadBulkUploadController.insertLeads`.
 *
 * The Apex method takes a single `String jsonRows` parameter (per
 * `.claude/standards/apex.md §"@AuraEnabled parameter shape"`) — so
 * the return value is a JSON **string**, not an object graph.
 *
 * The input rows are defensively deep-copied via `JSON.parse(JSON.stringify(...))`
 * first to strip any LWC `@track` ReactiveProxy wrapping that might
 * make PascalCase property reads return undefined.
 */
export function buildJsonRows(validRows) {
    const plainRows = JSON.parse(JSON.stringify(validRows));
    const payload = plainRows.map((r) => ({
        rowIndex: r.rowIndex,
        firstName: r.FirstName,
        lastName: r.LastName,
        company: r.Company,
        email: r.Email,
        phone: r.Phone,
        country: r.Country,
        theme: r.Theme
    }));
    return JSON.stringify(payload);
}

/**
 * Build the data URL for the "Download sample CSV" anchor. Returns a
 * `data:text/csv;charset=utf-8,...` URL whose body is one header row
 * + one sample data row. Derived from `ALL_HEADERS` so the template
 * stays in sync with what the parser accepts.
 */
export function buildSampleCsvDataUrl() {
    const header = ALL_HEADERS.join(',');
    const sampleRow = [
        'Aachal',
        'Sample',
        'Acme Hospital',
        'aachal.sample@example.com',
        '+91 80 0000 0000',
        'India',
        'Opthal'
    ].join(',');
    const csv = header + '\r\n' + sampleRow + '\r\n';
    return 'data:text/csv;charset=utf-8,' + encodeURIComponent(csv);
}