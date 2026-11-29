import React, { useEffect, useRef, useState } from 'react';

export const isSketchfabUrl = url => /^https:\/\/sketchfab\.com\/models\/[0-9a-f]{32}\/embed$/i.test(url || '');

export default function ArtifactModelViewer({ url, name = 'Mô hình hiện vật', style }) {
  return <Model key={url} url={url} name={name} style={style} />;
}

function Model({ url, name, style }) {
  const viewer = useRef(null);
  const [state, setState] = useState('loading');
  const [attempt, setAttempt] = useState(0);
  const [modelUrl, setModelUrl] = useState(url);
  const retryRequest = useRef(null), retryUrl = useRef(null);
  useEffect(() => () => { retryRequest.current?.abort(); if (retryUrl.current) URL.revokeObjectURL(retryUrl.current); }, []);
  async function retry() {
    retryRequest.current?.abort();
    const controller = new AbortController(); retryRequest.current = controller;
    setState('loading');
    try {
      // model-viewer caches failed loads by URL. A fresh object URL retries the exact
      // original resource without modifying signed URL query parameters.
      const response = await fetch(url, { cache: 'reload', signal: AbortSignal.any([controller.signal, AbortSignal.timeout(30000)]) });
      if (!response.ok) throw new Error('Model unavailable');
      const blob = await response.blob();
      if (!blob.size) throw new Error('Model empty');
      if (controller.signal.aborted) return;
      if (retryUrl.current) URL.revokeObjectURL(retryUrl.current);
      retryUrl.current = URL.createObjectURL(blob);
      setModelUrl(retryUrl.current); setAttempt(n => n + 1);
    } catch {
      if (!controller.signal.aborted) setState('error');
    }
  }
  useEffect(() => {
    if (isSketchfabUrl(url) || !url) return;
    const element = viewer.current;
    const loaded = () => setState('ready');
    const failed = () => setState('error');
    element.addEventListener('load', loaded);
    element.addEventListener('error', failed);
    const timer = setTimeout(() => setState(current => current === 'loading' ? 'error' : current), 30000);
    return () => { clearTimeout(timer); element.removeEventListener('load', loaded); element.removeEventListener('error', failed); };
  }, [url, attempt]);
  if (!url) return <p>Hiện vật chưa có mô hình 3D.</p>;
  if (isSketchfabUrl(url)) return <iframe title={name} src={url} allow="autoplay; fullscreen; xr-spatial-tracking" allowFullScreen referrerPolicy="strict-origin-when-cross-origin" style={{ border: 0, width: '100%', height: '100%', ...style }} />;
  return <div style={{ position: 'relative', width: '100%', height: '100%', ...style }}>
    {state === 'loading' && <p role="status" style={{ position: 'absolute', zIndex: 1 }}>Đang tải mô hình 3D…</p>}
    {state === 'error' && <div role="alert" style={{ position: 'absolute', zIndex: 1 }}><p>Không thể tải mô hình 3D. Vui lòng kiểm tra kết nối và thử lại.</p><button type="button" className="btn btn-secondary" onClick={retry}>Thử lại</button></div>}
    <model-viewer key={attempt} ref={viewer} src={modelUrl} alt={name} loading="eager" auto-rotate camera-controls ar shadow-intensity="1" style={{ width: '100%', height: '100%', opacity: state === 'ready' ? 1 : 0, pointerEvents: state === 'ready' ? 'auto' : 'none' }} />
  </div>;
}
