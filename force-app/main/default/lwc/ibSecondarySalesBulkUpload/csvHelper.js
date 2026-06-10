/**
 * csvHelper — pure-function CSV parsing + payload construction for the
 * ibSecondarySalesBulkUpload LWC. Mirrors the pattern from
 * ibLeadBulkUpload/csvHelper.js (F-09 proven) — kept free of LWC imports
 * so Jest tests exercise it in isolation.
 */

export const ALL_HEADERS = [
    'AccountName',
    'DistributorName',
    'SaleDate',
    'ProductCode',
    'Quantity',
    'UnitPrice',
    'SourceReference'
];
export const REQUIRED_HEADERS = ['AccountName', 'SaleDate', 'ProductCode', 'Quantity'];

export function normaliseHeader(h) {
    return (h || '').toLowerCase().replace(/[^a-z0-9]/g, '');
}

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
        if (!row.AccountName || !row.SaleDate || !row.ProductCode || !row.Quantity) {
            row.isValid = false;
            row.issue = 'AccountName, SaleDate, ProductCode and Quantity are required';
        }
        return row;
    });

    return { parsedRows, parseError: '' };
}

/**
 * Emit the payload as a JSON string — the Apex controller accepts a
 * single `String jsonRows` parameter per
 * `.claude/standards/apex.md §"@AuraEnabled parameter shape"` to bypass
 * the Aura marshaller defect.
 */
export function buildJsonRows(validRows) {
    const plainRows = JSON.parse(JSON.stringify(validRows));
    const payload = plainRows.map((r) => ({
        rowIndex: r.rowIndex,
        accountName: r.AccountName,
        distributorName: r.DistributorName,
        saleDate: r.SaleDate,
        productCode: r.ProductCode,
        quantity: r.Quantity,
        unitPrice: r.UnitPrice,
        sourceReference: r.SourceReference
    }));
    return JSON.stringify(payload);
}

export function buildSampleCsvDataUrl() {
    const header = ALL_HEADERS.join(',');
    const sampleRow = [
        'Acme Hospital',
        'Acme Distributor',
        '2026-04-01',
        'SKU-12345',
        '10',
        '500.00',
        'INV-2026-04-0001'
    ].join(',');
    const csv = header + '\r\n' + sampleRow + '\r\n';
    return 'data:text/csv;charset=utf-8,' + encodeURIComponent(csv);
}