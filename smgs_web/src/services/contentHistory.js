export function validateContentHistory(rows) {
  if (!Array.isArray(rows) || rows.some(row => !row || !Number.isInteger(row.id)
      || !Number.isInteger(row.versionNo) || typeof row.languageCode !== 'string'
      || typeof row.title !== 'string' || typeof row.description !== 'string')) {
    throw new Error('Danh sách phiên bản nội dung không hợp lệ. Vui lòng thử tải lại.');
  }
  return rows;
}
