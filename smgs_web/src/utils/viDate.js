export function isoToViDate(iso) {
  if (!iso || typeof iso !== 'string') return '';
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(iso.trim());
  if (!m) return '';
  return `${m[3]}/${m[2]}/${m[1]}`;
}

export function viDateToIso(raw) {
  const text = String(raw || '').trim();
  if (!text) return '';
  let dayStr, monthStr, yearStr;
  const sep = /^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$/.exec(text);
  const compact = !sep ? /^(\d{2})(\d{2})(\d{4})$/.exec(text) : null;
  if (sep) {
    [, dayStr, monthStr, yearStr] = sep;
  } else if (compact) {
    [, dayStr, monthStr, yearStr] = compact;
  } else {
    return null;
  }
  const day = Number(dayStr);
  const month = Number(monthStr);
  const year = Number(yearStr);
  if (year < 1900 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) {
    return null;
  }
  const dt = new Date(Date.UTC(year, month - 1, day));
  if (dt.getUTCFullYear() !== year || dt.getUTCMonth() !== month - 1 || dt.getUTCDate() !== day) {
    return null;
  }
  return `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}
