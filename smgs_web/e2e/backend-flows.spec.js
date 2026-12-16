import { test, expect } from '@playwright/test';
const staffId = '11111111-1111-4111-8111-111111111111';
async function fixture(page, role = 'Admin') {
  const writes = [], reads = [], errors = [];
  page.on('pageerror', error => errors.push(error.message));
  const state = {
    accounts: [{ id: staffId, fullName: 'Nhân viên thử', email: 'staff@example.invalid', phoneNumber: '0912345678', roles: ['Museum Staff'], assignments: [], isActive: true }],
    topics: [], artifactTopics: [], badges: [], questions: [{ id: 1, artifactId: 11, content: 'Câu hỏi chờ duyệt', explanation: 'Giải thích kiểm thử', languageCode: 'vi', status: 'draft', options: [{ id: 1, content: 'Lựa chọn đúng', isCorrect: true }, { id: 2, content: 'Lựa chọn khác', isCorrect: false }] }], quizzes: [], resources: [], products: [], rejectAccount: false,
    orders: [{ id: '22222222-2222-4222-8222-222222222222', museumId: 7, productName: 'Gói kiểm thử', productKind: 'digital', amount: 12000, currency: 'VND', seats: 1, buyerName: 'Khách kiểm thử', buyerDetails: {}, status: 'pending', createdAt: '2026-11-04T00:00:00Z' }],
    transactions: [{ id: '33333333-3333-4333-8333-333333333333', status: 'pending', createdAt: '2026-11-04T00:00:00Z' }],
  };
  const structure = { layout: 'floors', buildings: [{ id: 2, name: 'Nhà A' }], floors: [{ id: 3, buildingId: 2, buildingName: 'Nhà A', name: 'Tầng 1', levelNo: 1 }], galleries: [{ id: 4, floorId: 3, name: 'Phòng kiểm thử' }] };
  const museum = { id: 7, name: 'Bảo tàng kiểm thử', isActive: true };
  const artifact = { id: 11, museumId: 7, galleryId: 4, name: 'Hiện vật kiểm thử', code: 'HV-11', isActive: true, media: [] };
  await page.addInitScript(data => { localStorage.setItem('smgs_web_session', JSON.stringify(data)); }, { accessToken: 'fixture-token', fullName: 'Quản trị kiểm thử', email: 'tester@example.invalid', roles: [role], accessTokenExpiration: new Date(Date.now() + 3600000).toISOString() });
  await page.route('**/api/**', async route => {
    const request = route.request(), path = new URL(request.url()).pathname.replace(/^\/api\//, ''), method = request.method();
    const body = request.postDataJSON();
    const ok = data => route.fulfill({ status: 200, json: { data } });
    if (method !== 'GET') writes.push({ method, path, body }); else reads.push(request.url());
    if (path === 'museums' && method === 'GET') return ok({ items: [museum], totalPages: 1, totalCount: 1 });
    if (path === 'me/museums') return ok([museum]);
    if (path === 'museums/cities') return ok([]);
    if (path === 'artifacts' && method === 'POST') return ok({ ...body, id: 12, code: 'HV001', qrCode: 'SMGS-TEST' });
    if (path === 'artifacts') return ok({ items: state.artifactDeleted ? [] : [artifact], totalPages: 1, totalCount: state.artifactDeleted ? 0 : 1 });
    if (path === 'artifacts/11' && method === 'DELETE' && artifact.isActive === false) {
      state.artifactDeleted = true;
      return ok(null);
    }
    if (path === 'artifacts/11/visibility' && method === 'PATCH') { artifact.isActive = body.isVisible; return ok(null); }
    if (path === 'artifacts/11/ai/drafts') {
      if (state.holdAi) { await new Promise(r => setTimeout(r, 2000)); return route.fulfill({ status: 503, json: { message: 'Đã dừng fixture.' } }); }
      if (state.aiPartial && (body.excludeQuestions?.length || 0) >= 2) return route.fulfill({ status: 502, json: { message: 'Hạn mức AI chưa đủ để tạo tiếp.' } });
      if (state.aiFailure) return route.fulfill({ status: 503, json: { message: 'Model local chưa sẵn sàng.' } });
      const draft = body.mode === 'quiz'
        ? { question: `Câu hỏi fixture ${(body.excludeQuestions?.length || 0) + 1}: Hiện vật dùng để làm gì?`, options: ['Đựng nước', 'Lựa chọn B', 'Lựa chọn C', 'Lựa chọn D'], correctIndex: 0, explanation: 'Tư liệu ghi dùng để đựng nước.', evidenceQuote: 'Dùng để đựng nước.' }
        : { title: 'Thuyết minh kiểm thử', narrationText: 'Hiện vật này được dùng để đựng nước theo tư liệu bảo tàng.', evidenceQuotes: ['Dùng để đựng nước.'] };
      return ok({ artifactId: 11, mode: body.mode, languageCode: body.languageCode, isDraft: true, source: { artifactId: 11, text: 'Dùng để đựng nước.', contentVersionId: 91, versionNo: 1 }, draft });
    }
    if (path === 'artifacts/11/contents' && method === 'POST') { state.contentDraft = { ...body, status: 'pending_review' }; return ok({ id: 61, ...state.contentDraft }); }
    if (path === 'artifacts/11/ai/speech-preview') return route.fulfill({ status: 503, json: { message: 'Bộ đọc tiếng Việt đang bận. Vui lòng thử lại.' } });
    if (path === 'museums/7/galleries') return ok([{ id: 4, name: 'Phòng kiểm thử', floorId: 3 }]);
    if (path === 'museums/7/indoor-structure') return ok(structure);
    if (path === 'museums/7/galleries/4' && method === 'PUT') { Object.assign(structure.galleries[0], body); return ok(structure.galleries[0]); }
    if (path === 'admin/assignments') return ok(state.accounts.flatMap(u => u.assignments));
    if (path.startsWith('admin/assignments/') && method === 'DELETE') { state.accounts[0].assignments = state.accounts[0].assignments.filter(a => a.id !== Number(path.split('/').at(-1))); return ok(true); }
    if (path === 'admin/roles') return ok(['Admin', 'Museum Staff', 'Staff', 'Curator', 'Visitor']);
    if (path === 'admin/accounts' && method === 'GET') return ok({ items: state.accounts, totalPages: 1, totalCount: state.accounts.length });
    if (path === `admin/accounts/${staffId}` && method === 'GET') return ok(state.accounts[0]);
    if (path === `admin/accounts/${staffId}` && method === 'PUT') {
      if (state.rejectAccount) return route.fulfill({ status: 400, json: { message: 'Email đã được sử dụng.' } });
      Object.assign(state.accounts[0], body); return ok(state.accounts[0]);
    }
    if (path === `admin/accounts/${staffId}/roles` && method === 'PUT') { state.accounts[0].roles = body.roles; return ok(state.accounts[0]); }
    if (path === `admin/accounts/${staffId}/assignments` && method === 'GET') return ok(state.accounts[0].assignments);
    if (path === `admin/accounts/${staffId}/assignments` && method === 'POST') { const assignment = { id: 9, ...body, museumName: museum.name, galleryName: 'Phòng kiểm thử', artifactName: artifact.name }; state.accounts[0].assignments.push(assignment); return ok(assignment); }
    if (path === `admin/accounts/${staffId}/assignments/9` && method === 'DELETE') { state.accounts[0].assignments = []; return ok(true); }
    if (path === 'question-bank/questions' && method === 'GET') return ok(state.questions);
    if (path === 'question-bank/questions' && method === 'POST') { const row = { ...body, id: state.questions.length + 1, artifactId: 11, status: 'draft', options: body.options.map((o, i) => ({ ...o, id: i + 10 })) }; state.questions.push(row); return ok(row); }
    if (path === 'question-bank/questions/1/review') { state.questions[0].status = body.approve ? 'approved' : 'rejected'; return ok(state.questions[0]); }
    if (path === 'question-bank/quizzes' && method === 'GET') return ok(state.quizzes);
    if (path === 'question-bank/quizzes' && method === 'POST') { const row = { ...body, id: 5, status: 'draft', questions: body.questionIds.map(id => ({ questionId: id })) }; state.quizzes.push(row); return ok(row); }
    if (path === 'question-bank/quizzes/5/publish') { state.quizzes[0].status = 'published'; return ok(state.quizzes[0]); }
    if (path === 'commerce/museums/7/resources' && method === 'GET') return ok(state.resources);
    if (path === 'commerce/museums/7/resources' && method === 'POST') { const row = { ...body, id: 6, museumId: 7 }; state.resources.push(row); return ok(row); }
    if (path === 'commerce/museums/7/products/manage') return ok(state.products);
    if (path === 'commerce/museums/7/products' && method === 'POST') { const row = { ...body, id: 8, museumId: 7 }; state.products.push(row); return ok(row); }
    if (path === 'commerce/museums/7/orders') return ok(state.orders);
    if (path === `commerce/orders/${state.orders[0].id}/manage`) return ok({ order: state.orders[0], transactions: state.transactions, invoice: state.orders[0].status === 'paid' ? { number: 'SMGS-TEST', amount: 12000, currency: 'VND', buyerName: 'Khách kiểm thử', issuedAt: '2026-11-04T00:00:00Z' } : null });
    if (path === `commerce/payments/${state.transactions[0].id}/confirm`) { Object.assign(state.transactions[0], body, { status: body.succeeded ? 'succeeded' : 'failed' }); state.orders[0].status = body.succeeded ? 'paid' : 'pending'; return ok(state.transactions[0]); }
    if (path === 'commerce/museums/7/revenue') return ok([{ currency: 'VND', paidOrders: 1, revenue: 12000, failedAttempts: 0 }]);
    if (path === 'museums/7/topics' || path === 'topics') { if (method === 'GET') return ok({ items: state.topics, totalPages: 1, totalCount: state.topics.length }); const row = { ...body, id: 13, artifactCount: 0, isActive: true }; state.topics.push(row); return ok(row); }
    if (path === 'artifacts/11/topics') { if (method === 'PUT') state.artifactTopics = state.topics.filter(t => body.topicIds.includes(t.id)); return ok(state.artifactTopics); }
    if (path === 'gamification/badges') { if (method === 'POST') { const row = { id: 12, ...body, ruleJson: JSON.stringify({ Metric: body.metric, Threshold: body.threshold }) }; state.badges.push(row); return ok(row); } return ok(state.badges); }
    if (['feedbacks', 'feedbacks/museum/7', 'complaints', 'tours/manage', 'artifact-contents', 'artifacts/11/contents/versions', 'gamification/badges', 'museums/7/indoor-maps'].includes(path)) return ok([]);
    return route.fulfill({ status: 404, json: { message: `Fixture chưa hỗ trợ ${method} ${path}` } });
  });
  await page.goto('/');
  return { state, writes, reads, errors };
}

test('artifact creation requests an automatic code and submits selected museum topics', async ({ page }) => {
  const f = await fixture(page);
  f.state.topics = [{ id: 13, name: 'Gốm sứ' }, { id: 14, name: 'Lịch sử' }];
  await page.getByRole('button', { name: 'Nội dung & trải nghiệm', exact: true }).click();
  await page.getByRole('button', { name: 'Kho hiện vật', exact: true }).click();
  await page.getByRole('button', { name: 'Thêm hiện vật mới' }).click();
  await page.getByLabel('Tên hiện vật', { exact: true }).fill('Bình gốm');
  await page.getByRole('combobox', { name: 'Bảo tàng', exact: true }).selectOption('7');
  await expect(page.getByLabel('Mã hiện vật', { exact: true })).toHaveCount(0);
  await page.getByRole('checkbox', { name: 'Gốm sứ' }).check();
  await page.getByRole('checkbox', { name: 'Lịch sử' }).check();
  await page.getByRole('button', { name: 'Lưu hiện vật', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Thêm hiện vật', exact: true })).toBeHidden();
  expect(f.writes).toContainEqual({ method: 'POST', path: 'artifacts', body: expect.objectContaining({
    museumId: 7, name: 'Bình gốm', code: null, topicIds: [13, 14],
  }) });
});

test('account edits reject failures, change role, assign and revoke exact scope', async ({ page }) => {
  const f = await fixture(page);
  await page.getByRole('button', { name: 'Người dùng & Phân quyền', exact: true }).click();
  await page.getByRole('button', { name: 'Chi tiết & chỉnh sửa' }).click();
  const dialog = page.getByRole('dialog', { name: 'Chi tiết tài khoản' });
  f.state.rejectAccount = true;
  await dialog.getByLabel('Email', { exact: true }).fill('taken@example.invalid');
  await dialog.getByRole('button', { name: 'Lưu thông tin', exact: true }).click();
  await expect(dialog.getByRole('alert')).toContainText('Email đã được sử dụng');
  await expect(dialog.getByLabel('Email', { exact: true })).toHaveValue('taken@example.invalid');
  f.state.rejectAccount = false;
  await dialog.getByLabel('Họ và tên').fill('Nhân viên cập nhật');
  await dialog.getByLabel('Email', { exact: true }).fill('changed@example.invalid');
  await dialog.getByRole('button', { name: 'Lưu thông tin', exact: true }).click();
  await expect.poll(() => f.state.accounts[0].fullName).toBe('Nhân viên cập nhật');
  await expect(dialog.getByLabel('Vai trò', { exact: true })).toBeVisible();
  await dialog.getByLabel('Vai trò', { exact: true }).selectOption('Curator');
  await dialog.getByRole('button', { name: 'Lưu vai trò', exact: true }).click();
  await expect.poll(() => f.state.accounts[0].roles).toEqual(['Curator']);
  await dialog.getByLabel('Bảo tàng', { exact: true }).selectOption('7');
  await dialog.getByLabel('Phòng trưng bày', { exact: true }).selectOption('4');
  await dialog.getByLabel('Hiện vật', { exact: true }).selectOption('11');
  await dialog.getByRole('button', { name: 'Thêm phân công' }).click();
  await expect.poll(() => f.state.accounts[0].assignments.length).toBe(1);
  expect(f.state.accounts[0].assignments[0]).toMatchObject({ museumId: 7, galleryId: 4, artifactId: 11 });
  page.once('dialog', dialog => dialog.accept());
  await dialog.getByRole('button', { name: 'Thu hồi', exact: true }).click();
  await expect.poll(() => f.state.accounts[0].assignments.length).toBe(0);
  expect(f.errors).toEqual([]);
});
test('curator reviews a question, builds a quiz from approved questions and publishes', async ({ page }) => {
  const f = await fixture(page, 'Curator');
  await page.getByRole('button', { name: 'Thẩm định câu hỏi & quiz', exact: true }).click();
  await page.getByLabel('Hiện vật', { exact: true }).selectOption('11');
  await page.getByRole('button', { name: 'Thẩm định', exact: true }).click();
  await page.getByRole('dialog').getByRole('button', { name: 'Lưu', exact: true }).click();
  await expect.poll(() => f.state.questions[0].status).toBe('approved');
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await page.getByRole('button', { name: 'Tạo bộ câu hỏi', exact: true }).click();
  await page.getByLabel('Tên bộ câu hỏi').fill('Bộ câu hỏi đã duyệt');
  await page.getByRole('checkbox', { name: 'Câu hỏi chờ duyệt' }).check();
  await page.getByRole('dialog').getByRole('button', { name: 'Lưu', exact: true }).click();
  await expect.poll(() => f.state.quizzes.length).toBe(1);
  page.once('dialog', dialog => dialog.accept());
  await page.getByRole('button', { name: 'Xuất bản', exact: true }).click();
  await expect.poll(() => f.state.quizzes[0].status).toBe('published');
  expect(f.writes.find(r => r.path === 'question-bank/quizzes')?.body).toMatchObject({ questionIds: [1], questionsPerAttempt: 1 });
  expect(f.errors).toEqual([]);
});
test('museum staff creates question options with exactly one correct answer', async ({ page }) => {
  const f = await fixture(page, 'Museum Staff');
  await page.getByRole('button', { name: 'Ngân hàng câu hỏi', exact: true }).click();
  await page.getByLabel('Hiện vật', { exact: true }).selectOption('11');
  await page.getByRole('button', { name: 'Thêm câu hỏi', exact: true }).click();
  await page.getByLabel('Nội dung câu hỏi').fill('Câu hỏi được tạo từ form');
  await page.getByLabel('Nội dung đáp án 1').fill('Đáp án A');
  await page.getByLabel('Nội dung đáp án 2').fill('Đáp án B');
  await page.getByLabel('Đáp án đúng 2').check();
  await page.getByRole('dialog').getByRole('button', { name: 'Lưu', exact: true }).click();
  await expect.poll(() => f.state.questions.length).toBe(2);
  expect(f.state.questions[1].options.map(o => o.isCorrect)).toEqual([false, true]);
  await expect(page.getByRole('button', { name: 'Thẩm định', exact: true })).toHaveCount(0);
  expect(f.errors).toEqual([]);
});
test('commerce config saves real resource IDs and confirms payment before invoice appears', async ({ page }) => {
  const f = await fixture(page);
  await page.getByRole('button', { name: 'Dịch vụ số & giao dịch', exact: true }).click();
  await page.getByRole('button', { name: 'Nội dung & quyền', exact: true }).click();
  await page.getByRole('button', { name: 'Thêm nội dung / quyền', exact: true }).click();
  await page.getByRole('dialog').getByLabel('Tên', { exact: true }).fill('Thuyết minh hiện vật');
  await page.getByLabel('Mức truy cập').selectOption('premium');
  await page.getByLabel('Hiện vật liên quan').selectOption('11');
  await page.getByRole('button', { name: 'Lưu cấu hình', exact: true }).click();
  await expect.poll(() => f.state.resources.length).toBe(1);
  await page.getByRole('button', { name: 'Gói dịch vụ', exact: true }).click();
  await page.getByRole('button', { name: 'Thêm gói dịch vụ', exact: true }).click();
  await page.getByRole('dialog').getByLabel('Tên', { exact: true }).fill('Gói mới');
  await page.getByLabel('Giá', { exact: true }).fill('12000');
  await page.getByLabel('Thời hạn tính từ ngày tham quan (giờ)').fill('24');
  await page.getByRole('checkbox', { name: 'Thuyết minh hiện vật', exact: true }).check();
  await page.getByRole('button', { name: 'Lưu cấu hình', exact: true }).click();
  await expect.poll(() => f.state.products.length).toBe(1);
  expect(f.state.products[0]).toMatchObject({ resourceIds: [6], validityHours: 24, validityStartsAt: 'payment', price: 12000 });
  await page.getByRole('button', { name: 'Đơn hàng', exact: true }).click();
  await page.getByRole('button', { name: 'Chi tiết & đối soát' }).click();
  await expect(page.getByText('Thông tin hóa đơn', { exact: true })).toHaveCount(0);
  await page.getByRole('button', { name: 'Đối soát lần thanh toán này' }).click();
  await page.getByLabel('Mã tham chiếu thanh toán').fill('REF-REAL-TEST');
  page.once('dialog', dialog => dialog.accept());
  await page.getByRole('button', { name: 'Xác nhận đối soát', exact: true }).click();
  await expect(page.getByText('SMGS-TEST', { exact: true })).toBeVisible();
  expect(f.state.orders[0].status).toBe('paid');
  await page.getByRole('dialog').getByRole('button', { name: 'Đóng', exact: true }).click();
  await page.getByRole('button', { name: 'Báo cáo doanh thu', exact: true }).click();
  await expect(page.getByText('1 đơn đã thanh toán · 0 lần thanh toán thất bại')).toBeVisible();
  expect(f.reads.some(url => url.includes('/revenue?from=') && url.includes('to='))).toBe(true);
  expect(f.errors).toEqual([]);
});

test('topic creation and assignment persist the exact selected IDs', async ({ page }) => {
  const f = await fixture(page);
  await page.getByRole('button', { name: 'Chủ đề hiện vật', exact: true }).click();
  await page.getByRole('button', { name: 'Thêm chủ đề', exact: true }).click();
  await page.getByLabel('Tên chủ đề').fill('Văn hóa kiểm thử');
  await page.getByRole('button', { name: 'Lưu chủ đề', exact: true }).click();
  await expect.poll(() => f.state.topics.length).toBe(1);
  await page.getByLabel('Hiện vật để gán chủ đề').selectOption('11');
  await page.getByRole('checkbox', { name: 'Văn hóa kiểm thử', exact: true }).check();
  await page.getByRole('button', { name: 'Lưu danh sách chủ đề', exact: true }).click();
  await expect.poll(() => f.state.artifactTopics.length).toBe(1);
  expect(f.writes.find(r => r.path === 'artifacts/11/topics')?.body).toEqual({ topicIds: [13] });
  expect(f.errors).toEqual([]);
});
test('spatial editor sends real floor ID when editing a gallery', async ({ page }) => {
  const f = await fixture(page);
  await page.getByRole('button', { name: 'Bản đồ trong bảo tàng', exact: true }).click();
  await page.getByText('Quản lý tòa nhà, tầng & phòng trưng bày', { exact: true }).click();
  await page.getByRole('button', { name: 'Sửa phòng', exact: true }).click();
  await page.getByRole('dialog').getByLabel('Tên', { exact: true }).fill('Phòng đã cập nhật');
  await page.getByRole('dialog').getByRole('button', { name: 'Lưu', exact: true }).click();
  await expect(page.getByText('Phòng đã cập nhật', { exact: true })).toBeVisible();
  expect(f.writes.find(r => r.path === 'museums/7/galleries/4')?.body).toMatchObject({ name: 'Phòng đã cập nhật', floorId: 3 });
  expect(f.errors).toEqual([]);
});
test('badge definitions use the server rule JSON casing and create only on confirmation', async ({ page }) => {
  const f = await fixture(page);
  await page.getByRole('button', { name: 'Huy hiệu khám phá', exact: true }).click();
  await page.getByRole('button', { name: 'Tạo huy hiệu', exact: true }).click();
  await page.getByLabel('Mã huy hiệu').fill('TEST-3');
  await page.getByLabel('Tên huy hiệu').fill('Ba câu trả lời đúng');
  await page.getByLabel('Điều kiện').selectOption('quiz_correct');
  await page.getByLabel('Mốc đạt').fill('3');
  await page.getByRole('dialog').getByRole('button', { name: 'Tạo huy hiệu', exact: true }).click();
  await expect(page.getByText('Số câu trả lời đúng: 3', { exact: true })).toBeVisible();
  expect(f.state.badges[0]).toMatchObject({ metric: 'quiz_correct', threshold: 3, museumId: null });
  expect(f.errors).toEqual([]);
});

test('AI quiz suggestions enter the editable question bank instead of artifact-content review', async ({ page }) => {
  const f = await fixture(page, 'Museum Staff');
  await page.locator('.sidebar-item').filter({ hasText: 'Xưởng nội dung AI' }).click();
  await page.getByRole('button', { name: 'Bộ câu hỏi trắc nghiệm', exact: true }).click();
  await page.getByLabel('Số lượng câu hỏi').selectOption('1');
  await page.getByRole('button', { name: 'Sinh nội dung bằng AI', exact: true }).click();
  await expect(page.getByLabel('Nội dung bản nháp', { exact: true })).toBeVisible();
  await page.getByLabel('Nội dung bản nháp', { exact: true }).fill(JSON.stringify([{ question: 'Câu gợi ý đã hiệu đính', options: ['Dữ kiện đã kiểm chứng', 'Lựa chọn còn lại'], correctIndex: 0, explanation: 'Cần đối chiếu tài liệu bảo tàng' }]));
  await page.getByRole('button', { name: 'Chỉnh sửa & lưu vào Ngân hàng câu hỏi', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Gợi ý từ Xưởng AI (1 câu)', exact: true })).toBeVisible();
  expect(f.writes.every(r => r.path.endsWith('/ai/drafts'))).toBe(true);
  await page.getByRole('button', { name: 'Chỉnh sửa & lưu', exact: true }).click();
  await expect(page.getByLabel('Nội dung câu hỏi')).toHaveValue('Câu gợi ý đã hiệu đính');
  await page.getByRole('dialog').getByRole('button', { name: 'Lưu', exact: true }).click();
  await expect.poll(() => f.state.questions.length).toBe(2);
  expect(f.writes.filter(r => r.path.includes('/contents'))).toEqual([]);
  expect(f.state.questions[1].status).toBe('draft');
  await expect(page.getByRole('button', { name: '✓ Đã lưu câu', exact: true })).toBeDisabled();
  expect(f.errors).toEqual([]);
});

test('Museum Staff defaults to five quiz drafts and excludes all previous questions', async ({ page }) => {
  const f = await fixture(page, 'Museum Staff');
  await page.locator('.sidebar-item').filter({ hasText: 'Xưởng nội dung AI' }).click();
  await page.getByRole('button', { name: 'Bộ câu hỏi trắc nghiệm', exact: true }).click();
  await expect(page.getByLabel('Số lượng câu hỏi')).toHaveValue('5');
  await page.getByRole('button', { name: 'Sinh nội dung bằng AI', exact: true }).click();
  await expect(page.getByLabel('Nội dung bản nháp')).toBeVisible({ timeout: 15000 });
  const drafts = JSON.parse(await page.getByLabel('Nội dung bản nháp').inputValue());
  expect(drafts).toHaveLength(5);
  expect(new Set(drafts.map(d => d.question)).size).toBe(5);
  const calls = f.writes.filter(r => r.path === 'artifacts/11/ai/drafts');
  expect(calls.map(r => r.body.excludeQuestions.length)).toEqual([0, 1, 2, 3, 4]);
  expect(calls[4].body.excludeQuestions).toEqual(drafts.slice(0, 4).map(d => d.question));
  expect(f.writes.filter(r => !r.path.endsWith('/ai/drafts'))).toEqual([]);
  await page.getByRole('button', { name: 'Chỉnh sửa & lưu vào Ngân hàng câu hỏi', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Gợi ý từ Xưởng AI (5 câu)', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Lưu tất cả (5 câu) vào Ngân hàng', exact: true }).click();
  await expect.poll(() => f.state.questions.length).toBe(6);
  expect(f.state.questions.slice(1).every(q => q.status === 'draft')).toBe(true);
  expect(f.writes.some(r => /review|publish|contents/.test(r.path))).toBe(false);
  expect(f.errors).toEqual([]);
});

test('partial quiz output states two of five and preserves the actual AI failure', async ({ page }) => {
  const f = await fixture(page, 'Museum Staff');
  f.state.aiPartial = true;
  await page.locator('.sidebar-item').filter({ hasText: 'Xưởng nội dung AI' }).click();
  await page.getByRole('button', { name: 'Bộ câu hỏi trắc nghiệm', exact: true }).click();
  await page.getByRole('button', { name: 'Sinh nội dung bằng AI', exact: true }).click();
  await expect(page.getByLabel('Nội dung bản nháp')).toBeVisible({ timeout: 25000 });
  expect(JSON.parse(await page.getByLabel('Nội dung bản nháp').inputValue())).toHaveLength(2);
  await expect(page.getByRole('alert')).toContainText('Mới tạo 2/5');
  await expect(page.getByRole('alert')).toContainText('Hạn mức AI chưa đủ');
  expect(f.errors).toEqual([]);
});

test('cancelling a quiz run unlocks the studio configuration', async ({ page }) => {
  const f = await fixture(page, 'Museum Staff');
  f.state.holdAi = true;
  await page.locator('.sidebar-item').filter({ hasText: 'Xưởng nội dung AI' }).click();
  await page.getByRole('button', { name: 'Bộ câu hỏi trắc nghiệm', exact: true }).click();
  await page.getByRole('button', { name: 'Sinh nội dung bằng AI', exact: true }).click();
  await page.getByRole('button', { name: 'Hủy', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Sinh nội dung bằng AI', exact: true })).toBeEnabled();
  await expect(page.getByLabel('Số lượng câu hỏi')).toBeEnabled();
  expect(f.errors).toEqual([]);
});

test('Staff edits Vietnamese and English manual narration independently of AI', async ({ page }) => {
  const f = await fixture(page, 'Museum Staff');
  await page.locator('.sidebar-item').filter({ hasText: 'Xưởng nội dung AI' }).click();
  await page.getByRole('button', { name: 'Soạn thủ công', exact: true }).click();
  const vietnamese = page.getByLabel('Nội dung tiếng Việt', { exact: true });
  await vietnamese.fill('Thuyết minh tiếng Việt đang soạn.');
  await page.getByLabel('Tiêu đề tiếng Anh').fill('Museum vessel');
  await page.getByLabel('Nội dung tiếng Anh').fill('This vessel was used to store water.');
  await page.getByRole('button', { name: 'Tạo bằng AI', exact: true }).click();
  await page.getByRole('button', { name: 'Sinh nội dung song ngữ bằng AI', exact: true }).click();
  await page.getByRole('button', { name: /^EN · English/ }).click();
  await expect(page.getByLabel('Nội dung bản nháp · English', { exact: true })).toHaveValue(/đựng nước/);
  expect(f.writes.filter(r => r.path.endsWith('/speech-preview')).map(r => r.body.languageCode)).toEqual(['vi', 'en']);
  await page.getByRole('button', { name: 'Soạn thủ công', exact: true }).click();
  await page.getByRole('button', { name: 'Gửi bản tiếng Anh để kiểm duyệt' }).click();
  await expect.poll(() => f.state.contentDraft).toMatchObject({
    title: 'Museum vessel', languageCode: 'en', isAiGenerated: false, narrationText: 'This vessel was used to store water.',
  });
  await expect(vietnamese).toHaveValue('Thuyết minh tiếng Việt đang soạn.');
  expect(f.errors).toEqual([]);
});

test('Admin creates a Vietnamese narration draft and submits both text fields for review', async ({ page }) => {
  const f = await fixture(page, 'Admin');
  await page.getByRole('button', { name: 'Xưởng nội dung AI', exact: true }).click();
  await page.getByLabel('Tư liệu nguồn bổ sung').fill('Hiện vật được dùng để đựng nước theo tư liệu đã kiểm chứng.');
  await page.getByRole('button', { name: 'Sinh nội dung bằng AI', exact: true }).click();
  await expect(page.getByLabel('Nội dung bản nháp', { exact: true })).toHaveValue(/đựng nước/);
  expect(f.state.contentDraft).toBeUndefined();
  await page.evaluate(() => window.scrollTo(0, 0));
  await page.screenshot({ path: 'test-results/staff-ai-narration-desktop.png' });
  await page.getByRole('button', { name: 'Gửi sang Hàng đợi Kiểm duyệt', exact: true }).click();
  await expect.poll(() => f.state.contentDraft?.status).toBe('pending_review');
  expect(f.state.contentDraft).toMatchObject({ languageCode: 'vi', isAiGenerated: true });
  expect(f.state.contentDraft.narrationText).toBe(f.state.contentDraft.description);
  expect(f.errors).toEqual([]);
});

test('content review locks repeat clicks and closing until the decision request finishes', async ({ page }) => {
  await fixture(page, 'Curator');
  let calls = 0, finish;
  const version = { id: 61, artifactId: 11, museumId: 7, title: 'Bản thảo kiểm tra khóa', description: 'Nội dung hiện vật đã kiểm chứng.',
    narrationText: 'Nội dung hiện vật đã kiểm chứng.', evidenceExcerpt: 'Đoạn trích hồ sơ hiện vật kiểm chứng.', languageCode: 'vi', versionNo: 2, status: 'pending_review', isAiGenerated: true };
  await page.route('**/api/artifact-contents**', async route => {
    const request = route.request();
    if (request.method() === 'POST') {
      calls++;
      await new Promise(resolve => { finish = resolve; });
      return route.fulfill({ status: 409, json: { message: 'Nội dung vừa được thay đổi. Vui lòng tải lại.' } });
    }
    const url = new URL(request.url());
    const data = url.pathname.endsWith('/61') ? version : (url.searchParams.get('status') === 'pending_review' ? [version] : []);
    return route.fulfill({ json: { data } });
  });
  await page.reload();
  await page.locator('.sidebar-item').filter({ hasText: 'Hàng đợi phê duyệt' }).click();
  await page.getByText(version.title, { exact: true }).first().click();
  await page.getByRole('button', { name: 'Phê duyệt & Xuất bản ngay', exact: true }).click();
  const confirm = page.getByRole('button', { name: 'Xác nhận thi hành', exact: true });
  await confirm.evaluate(button => { button.click(); button.click(); });
  await expect.poll(() => calls).toBe(1);
  await expect(page.getByRole('button', { name: 'Đang xử lý…', exact: true })).toBeDisabled();
  await page.locator('.dialog-icon-close').click();
  await expect(page.locator('.dialog-icon-close')).toBeVisible();
  finish();
  await expect(page.getByRole('button', { name: 'Xác nhận thi hành', exact: true })).toBeEnabled();
  await expect(page.locator('.dialog-icon-close')).toBeVisible();
  expect(calls).toBe(1);
});

test('artifact overview edits a selected version in place and reverses visibility', async ({ page }) => {
  const f = await fixture(page);
  const version = { id: 1, versionNo: 1, title: 'Bình cổ', description: 'Bản đã xuất bản', languageCode: 'vi', isCurrent: true, status: 'published' };
  const versions = [version, { ...version, id: 2, versionNo: 2, isCurrent: false, status: 'rejected', description: 'Bản cần sửa' }];
  await page.route('**/api/artifacts/11/contents/versions', route => route.fulfill({ json: { data: versions } }));
  await page.locator('.sidebar-item').filter({ hasText: 'Kho hiện vật' }).click();
  await page.getByRole('button', { name: 'Hiện vật kiểm thử', exact: true }).click();
  await expect(page.getByText('Bản đã xuất bản', { exact: true })).toBeVisible();
  await page.getByLabel('Phiên bản (2)').selectOption('2');
  await page.getByRole('button', { name: 'Chỉnh sửa nội dung' }).click();
  await expect(page.getByLabel('Nội dung mô tả')).toHaveValue('Bản cần sửa');
  await page.getByLabel('Nội dung mô tả').fill('Nội dung đã sửa');
  await page.getByRole('button', { name: 'Gửi phiên bản mới để duyệt' }).click();
  await expect(page.getByText('Đã gửi phiên bản mới để kiểm duyệt.')).toBeVisible();
  expect(f.state.contentDraft).toMatchObject({ description: 'Nội dung đã sửa', languageCode: 'vi', isAiGenerated: false });
  await page.getByRole('button', { name: 'Đóng cửa sổ' }).click();
  for (const label of ['Ẩn hiện vật', 'Hiện lại hiện vật']) {
    await page.getByRole('button', { name: 'Thao tác khác' }).click();
    await page.getByRole('button', { name: label, exact: true }).click();
    await page.getByRole('alertdialog').getByRole('button', { name: label, exact: true }).click();
    await expect.poll(() => f.writes.filter(w => w.path.endsWith('/visibility')).at(-1)?.body.isVisible).toBe(label === 'Hiện lại hiện vật');
    await expect(page.getByRole('button', { name: 'Hiện vật kiểm thử', exact: true })).toBeVisible();
  }
});
test('administrator must hide the artifact and confirm before permanent deletion', async ({ page }) => {
  const f = await fixture(page);
  await page.locator('.sidebar-item').filter({ hasText: 'Kho hiện vật' }).click();
  const menu = page.getByRole('button', { name: 'Thao tác khác' });
  await menu.click();
  const remove = page.getByRole('button', { name: 'Xóa hiện vật', exact: true });
  await expect(remove).toHaveCount(0);
  await page.getByRole('button', { name: 'Ẩn hiện vật', exact: true }).click();
  await page.getByRole('alertdialog').getByRole('button', { name: 'Ẩn hiện vật' }).click();
  await expect(page.getByText('Đã ẩn', { exact: true })).toBeVisible();
  await menu.click();
  await remove.click();
  expect(f.writes.some(w => w.method === 'DELETE')).toBe(false);
  await page.getByRole('alertdialog').getByRole('button', { name: 'Xóa vĩnh viễn' }).click();
  await expect.poll(() => f.state.artifactDeleted).toBe(true);
  await expect(page.getByRole('button', { name: 'Hiện vật kiểm thử', exact: true })).toHaveCount(0);
});

test('malformed content history renders a retry state instead of crashing', async ({ page }) => {
  await page.goto('/');
  let valid = false;
  await page.route('**/api/artifacts/11/contents/versions', route => route.fulfill({ json: { data: valid
    ? [{ id: 1, versionNo: 2, languageCode: 'vi', title: 'Nội dung khôi phục', description: 'Lịch sử hợp lệ' }] : null } }));
  await page.evaluate(async () => {
    const React = (await import('/node_modules/.vite/deps/react.js')).default;
    const { createRoot } = (await import('/node_modules/.vite/deps/react-dom_client.js')).default;
    const { default: History } = await import('/src/components/artifacts/ArtifactContentManager.jsx');
    document.getElementById('root').remove();
    const host = document.createElement('div'); document.body.append(host);
    createRoot(host).render(React.createElement(History, { artifactId: 11 }));
  });
  await expect(page.getByRole('alert')).toContainText('Danh sách phiên bản nội dung không hợp lệ');
  valid = true;
  await page.getByRole('button', { name: 'Thử lại', exact: true }).click();
  await expect(page.getByText('Lịch sử hợp lệ', { exact: true })).toBeVisible();
});

test('GLB load error offers retry and a subsequent load clears loading', async ({ page }) => {
  await page.goto('/');
  const json = Buffer.from(JSON.stringify({ asset: { version: '2.0' }, scene: 0, scenes: [{ nodes: [0] }], nodes: [{ mesh: 0 }],
    meshes: [{ primitives: [{ attributes: { POSITION: 0 } }] }], buffers: [{ byteLength: 36 }],
    bufferViews: [{ buffer: 0, byteOffset: 0, byteLength: 36, target: 34962 }],
    accessors: [{ bufferView: 0, componentType: 5126, count: 3, type: 'VEC3', min: [0, 0, 0], max: [1, 1, 0] }] }));
  const jsonSize = Math.ceil(json.length / 4) * 4;
  const glb = Buffer.alloc(12 + 8 + jsonSize + 8 + 36);
  glb.writeUInt32LE(0x46546c67, 0); glb.writeUInt32LE(2, 4); glb.writeUInt32LE(glb.length, 8);
  glb.writeUInt32LE(jsonSize, 12); glb.writeUInt32LE(0x4e4f534a, 16);
  glb.fill(32, 20, 20 + jsonSize); json.copy(glb, 20);
  glb.writeUInt32LE(36, 20 + jsonSize); glb.writeUInt32LE(0x004e4942, 24 + jsonSize);
  [0, 0, 0, 1, 0, 0, 0, 1, 0].forEach((value, index) => glb.writeFloatLE(value, 28 + jsonSize + index * 4));
  let modelCalls = 0, finishModel;
  await page.route('**/wf01-model.glb', async route => {
    if (++modelCalls === 1) return route.abort();
    await new Promise(resolve => { finishModel = resolve; });
    return route.fulfill({ contentType: 'model/gltf-binary', body: glb });
  });
  await page.evaluate(async () => {
    const React = (await import('/node_modules/.vite/deps/react.js')).default;
    const { createRoot } = (await import('/node_modules/.vite/deps/react-dom_client.js')).default;
    const { default: Viewer } = await import('/src/components/common/ArtifactModelViewer.jsx');
    document.getElementById('root').remove();
    const host = document.createElement('div'); document.body.append(host);
    createRoot(host).render(React.createElement(Viewer, { url: '/wf01-model.glb', style: { height: 300 } }));
  });
  await expect(page.locator('model-viewer')).toHaveCount(1);
  await expect(page.getByRole('alert')).toContainText('Không thể tải mô hình 3D');
  await page.getByRole('button', { name: 'Thử lại', exact: true }).click();
  await expect(page.locator('p[role="status"]')).toContainText('Đang tải mô hình 3D');
  await expect.poll(() => modelCalls).toBe(2);
  finishModel();
  await expect(page.locator('p[role="status"]')).toHaveCount(0);
  await expect(page.locator('model-viewer')).toBeVisible();
  await expect(page.locator('model-viewer')).toHaveAttribute('camera-controls', '');
});

test('Question bank opens AI quiz mode and unavailable model does not fabricate output', async ({ page }) => {
  const f = await fixture(page, 'Museum Staff');
  await page.getByRole('button', { name: 'Ngân hàng câu hỏi', exact: true }).click();
  await page.getByRole('combobox', { name: 'Hiện vật', exact: true }).selectOption('11');
  await page.getByRole('button', { name: 'AI gợi ý câu hỏi', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Bộ câu hỏi trắc nghiệm', exact: true })).toHaveAttribute('aria-pressed', 'true');
  f.state.aiFailure = true;
  await page.getByRole('button', { name: 'Sinh nội dung bằng AI', exact: true }).click();
  await expect(page.getByRole('alert')).toContainText('Model local chưa sẵn sàng');
  await expect(page.getByLabel('Nội dung bản nháp', { exact: true })).toHaveCount(0);
  expect(f.writes.filter(r => r.path.includes('/contents') || r.path === 'question-bank/questions')).toEqual([]);
});

test('Studio speech uses edited text and shows retry without pretending to play when TTS fails', async ({ page }) => {
  const f = await fixture(page, 'Admin');
  await page.locator('.sidebar-item').filter({ hasText: 'Xưởng nội dung AI' }).click();
  await page.getByRole('button', { name: 'Sinh nội dung bằng AI', exact: true }).click();
  await page.getByLabel('Nội dung bản nháp', { exact: true }).fill('Bản thuyết minh vừa được hiệu đính.');
  const panel = page.getByRole('region', { name: 'Nghe bản thuyết minh', exact: true });
  await panel.getByRole('button', { name: 'Tạo giọng đọc', exact: true }).click();
  await expect(panel.getByRole('alert')).toContainText('Bộ đọc tiếng Việt đang bận');
  await expect(panel.locator('audio')).toHaveCount(0);
  await expect(panel.getByRole('button', { name: 'Tạo giọng đọc', exact: true })).toBeEnabled();
  expect(f.writes.find(r => r.path.endsWith('/speech-preview'))?.body.text).toBe('Bản thuyết minh vừa được hiệu đính.');
  expect(f.state.contentDraft).toBeUndefined();
  expect(f.errors).toEqual([]);
});

test('administrator sets room density and restores the museum default', async ({ page }) => {
  await fixture(page);
  let override;
  const defaults = {medium: 6, high: 11};
  await page.route('**/api/museums/7/density**', route => {
    const req = route.request();
    if (req.method() === 'PUT') override = req.postDataJSON();
    if (req.method() === 'DELETE') override = null;
    return route.fulfill({json:{data:{defaults, rooms:[{galleryId:4, count:8, level:'medium', custom:!!override, limits:override || defaults}]}}});
  });
  await page.getByRole('button', {name:'Bản đồ trong bảo tàng',exact:true}).click();
  await page.getByText('Mật độ khách theo phòng').click();
  await page.getByLabel('Áp dụng cho').selectOption('4');
  await page.getByLabel('Vừa từ (người)').fill('12');
  await expect(page.getByText('Lưu riêng cho phòng')).toBeDisabled();
  await page.getByLabel('Vừa từ (người)').fill('3');
  await page.getByText('Lưu riêng cho phòng').click();
  await page.getByText('Dùng lại mặc định').click();
  await expect(page.getByLabel('Vừa từ (người)')).toHaveValue('6');
});

test('selecting an existing indoor map opens its editor', async ({ page }) => {
  await fixture(page);
  let draft = { id: 41, floorId: 3, name: 'Sơ đồ kiểm thử', revision: 1, imageKey: 'plan', imageWidth: 600, imageHeight: 400, nodes: [], edges: [],
    markers: [{ id: 'pin', type: 'artifact', artifactId: 11, label: 'Bình', x: .85, y: .35 }] };
  const reply = (route, data) => route.fulfill({ json: { data } });
  await page.route('**/api/museums/7/indoor-maps', route => reply(route, [draft]));
  await page.route('**/api/indoor-maps/41/draft', route => {
    if (route.request().method() === 'PUT') draft = { ...draft, ...route.request().postDataJSON(), revision: draft.revision + 1 };
    return reply(route, draft);
  });
  await page.route('**/api/indoor-maps/41/image?*', route => route.fulfill({ contentType: 'image/svg+xml', body: '<svg xmlns="http://www.w3.org/2000/svg" width="600" height="400"/>' }));
  await page.route('**/api/indoor-maps/41/links', route => reply(route, {
    artifacts: [{ id: 11, name: 'Bình', galleryId: 4, galleryName: 'A', floorId: 3 }], galleries: [{ id: 4, name: 'A' }]
  }));
  await page.getByRole('button', { name: 'Bản đồ trong bảo tàng', exact: true }).click();
  await page.getByRole('tab', { name: 'Sơ đồ hiện có' }).click();
  await page.getByLabel('Chọn sơ đồ cần chỉnh sửa').selectOption('41');
  await expect(page.getByRole('heading', { name: draft.name })).toBeVisible();
  await page.getByLabel('Khoanh vùng phòng').selectOption('4');
  await page.getByLabel('Số phòng').fill('12');
  const canvas = page.locator('svg.indoor-canvas');
  await canvas.scrollIntoViewIfNeeded();
  async function screen(x, y) {
    return canvas.evaluate((svg, [x,y]) => {
      const p = new DOMPoint(x * 600, y * 400).matrixTransform(svg.getScreenCTM());
      return { x: p.x, y: p.y };
    }, [x,y]);
  }
  for (const [x,y] of [[.1,.15],[.6,.15],[.6,.65],[.1,.65]]) {
    const p = await screen(x,y);
    await page.mouse.click(p.x, p.y);
  }
  await page.getByRole('button', { name: 'Hoàn tất đường bao' }).click();
  await page.getByRole('button', { name: 'Lưu bản nháp' }).click();
  await expect(page.getByText('Đã lưu bản nháp.', {exact:true})).toBeVisible();
  expect(draft.roomZones[0].points).toHaveLength(4);
  expect(draft.roomZones[0].roomNumber).toBe(12);
  const publish = page.getByRole('button', {name:'Xuất bản',exact:true});
  await expect(publish).toBeDisabled();
  await expect(page.getByText('Bình đang nằm ngoài đường bao phòng A.')).toBeVisible();
  await canvas.scrollIntoViewIfNeeded();
  const start = await screen(.85,.35), end = await screen(.35,.35);
  await page.mouse.move(start.x,start.y); await page.mouse.down();
  await page.mouse.move(end.x,end.y,{steps:5}); await page.mouse.up();
  await expect(page.getByText('Bình đang nằm ngoài đường bao phòng A.')).toHaveCount(0);
  await page.getByRole('button', {name:'Lưu bản nháp'}).click();
  await expect(publish).toBeEnabled();
  await page.getByRole('button', { name: 'Xóa vùng', exact: true }).click();
  await page.getByRole('alertdialog').getByRole('button', { name: 'Xóa', exact: true }).click();
  await page.getByRole('button', { name: 'Lưu bản nháp' }).click();
  await expect.poll(() => draft.roomZones).toEqual([]);
});
