import React from 'react';
import { backend } from '../../services/backend';
import { Empty, LoadState, useData } from '../common/BusinessUI';
import { validateContentHistory } from '../../services/contentHistory';

const statusLabels = {
  published: 'Đang xuất bản',
  pending_review: 'Chờ duyệt',
  rejected: 'Đã từ chối',
};

function ContentVersion({ content }) {
  return (
    <>
      <p style={{ whiteSpace: 'pre-wrap' }}>{content.description}</p>
      {content.narrationText && content.narrationText.trim() !== content.description?.trim() && (
        <>
          <strong>Kịch bản thuyết minh</strong>
          <p style={{ whiteSpace: 'pre-wrap' }}>{content.narrationText}</p>
        </>
      )}
    </>
  );
}

export default function ArtifactContentManager({ artifactId }) {
  const resource = useData(
    `artifact-content:${artifactId}`,
    async signal => validateContentHistory(await backend(`artifacts/${artifactId}/contents/versions`, { signal })),
    [],
  );

  const byLanguage = new Map();
  for (const content of resource.data) {
    const versions = byLanguage.get(content.languageCode) ?? [];
    versions.push(content);
    byLanguage.set(content.languageCode, versions);
  }

  return (
    <section className="card business-card" style={{ padding: 16, marginTop: 20 }}>
      <h4 className="card-title">Nội dung đã nhập</h4>
      <LoadState resource={resource}>
        {byLanguage.size === 0 ? <Empty>Hiện vật chưa có nội dung đã nhập.</Empty> :
          [...byLanguage].map(([language, versions]) => {
            const current = versions.find(version => version.isCurrent);
            const latest = versions.find(version => version.status !== 'archived');
            const historical = versions.filter(version => version.status === 'archived');

            return (
              <article key={language} style={{ marginTop: 16 }}>
                <h5>{language.toUpperCase()}</h5>
                {[current, latest === current ? null : latest].filter(Boolean).map(content => (
                  <section key={content.id}>
                    <strong>v{content.versionNo} · {content.title} · {statusLabels[content.status]}</strong>
                    <ContentVersion content={content} />
                  </section>
                ))}
                {historical.length > 0 && <h6>Lịch sử xuất bản</h6>}
                {historical.map(content => (
                  <details key={content.id}>
                    <summary>v{content.versionNo} · {content.title}</summary>
                    <ContentVersion content={content} />
                  </details>
                ))}
              </article>
            );
          })}
      </LoadState>
    </section>
  );
}
