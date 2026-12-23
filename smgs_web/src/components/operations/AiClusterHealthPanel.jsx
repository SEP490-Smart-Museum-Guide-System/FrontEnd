import React, { useState, useEffect } from 'react';
import {
  Box,
  Eye,
  Headphones,
  RefreshCw,
  Server,
  Volume2
} from 'lucide-react';
import { ErrorNotice } from '../common/BusinessUI';
import { apiErrorMessage } from '../../services/apiErrors';
import { checkTtsHealthApi, generateSpeechApi } from '../../services/ttsApi';
import { checkVisionHealthApi } from '../../services/visionApi';
import { checkScanHealthApi } from '../../services/scan3dApi';

export default function AiClusterHealthPanel() {
  const [loading, setLoading] = useState(false);
  const [lastCheck, setLastCheck] = useState(null);
  const [ttsSampleText, setTtsSampleText] = useState('Trống đồng Ngọc Lũ là tuyệt tác đỉnh cao của nghệ thuật đúc đồng Đông Sơn.');
  const [ttsPlaying, setTtsPlaying] = useState(false);
  const [ttsAudioUrl, setTtsAudioUrl] = useState(null);
  const [ttsError, setTtsError] = useState('');
  const [activeTab, setActiveTab] = useState('overview'); // 'overview' | 'interactive_test'

  const [statuses, setStatuses] = useState({
    tts: { name: 'TTS AI Microservice', port: 8000, status: 'unknown', latency: 0, details: null },
    vision: { name: 'AI Vision Microservice', port: 8001, status: 'unknown', latency: 0, details: null },
    scan: { name: '3D Photogrammetry Scan', port: 8002, status: 'unknown', latency: 0, details: null },
    backend: { name: 'SMGS Backend Core API', port: 5169, status: 'unknown', latency: 0, details: null }
  });

  const checkAllServices = async () => {
    setLoading(true);

    // 1. Check TTS (Port 8000)
    const ttsStart = performance.now();
    let ttsRes = { ok: false, status: 'offline' };
    try {
      ttsRes = await checkTtsHealthApi();
    } catch {
      ttsRes = { ok: false, status: 'offline' };
    }
    const ttsLatency = Math.round(performance.now() - ttsStart);

    // 2. Check Vision (Port 8001)
    const visionStart = performance.now();
    let visionRes = { ok: false, status: 'offline' };
    try {
      visionRes = await checkVisionHealthApi();
    } catch {
      visionRes = { ok: false, status: 'offline' };
    }
    const visionLatency = Math.round(performance.now() - visionStart);

    // 3. Check 3D Scan (Port 8002)
    const scanStart = performance.now();
    let scanRes = { ok: false, status: 'offline' };
    try {
      scanRes = await checkScanHealthApi();
    } catch {
      scanRes = { ok: false, status: 'offline' };
    }
    const scanLatency = Math.round(performance.now() - scanStart);

    // 4. Check Backend Core API
    const beStart = performance.now();
    let beRes = { ok: false, status: 'offline' };
    try {
      const res = await fetch((import.meta.env.VITE_API_BASE_URL || '/api').replace(/\/+$/, '') + '/museums', { signal: AbortSignal.timeout(3000) });
      beRes = { ok: res.ok, status: res.ok ? 'ok' : 'unavailable' };
    } catch {
      beRes = { ok: false, status: 'offline' };
    }
    const beLatency = Math.round(performance.now() - beStart);

    setStatuses({
      tts: {
        name: 'TTS AI Service',
        port: 8000,
        status: ttsRes.ok ? 'online' : 'offline',
        latency: ttsLatency,
        details: ttsRes.ok
          ? `Dịch vụ: ${ttsRes.service || 'TTS'}${ttsRes.voice ? ` (${ttsRes.voice})` : ''}`
          : 'Dịch vụ giọng đọc chưa sẵn sàng'
      },
      vision: {
        name: 'AI Vision Service',
        port: 8001,
        status: visionRes.ok ? 'online' : 'offline',
        latency: visionLatency,
        details: visionRes.ok
          ? `Mô hình sẵn sàng · ${visionRes.referenceCount ?? 0} ảnh tham chiếu`
          : 'Dịch vụ nhận diện chưa sẵn sàng'
      },
      scan: {
        name: '3D Photogrammetry Scan',
        port: 8002,
        status: scanRes.ok ? 'online' : 'offline',
        latency: scanLatency,
        details: scanRes.ok
          ? `Worker 3D · ${scanRes.colmapAvailable ? 'COLMAP sẵn sàng' : 'Chờ cấu hình'}`
          : 'Dịch vụ quét 3D chưa sẵn sàng'
      },
      backend: {
        name: 'SMGS Backend Core API',
        port: 5169,
        status: beRes.ok ? 'online' : 'offline',
        latency: beLatency,
        details: beRes.ok ? 'Máy chủ API trung tâm đang phản hồi bình thường' : 'Không kết nối được máy chủ API'
      }
    });

    setLastCheck(new Date().toLocaleTimeString('vi-VN'));
    setLoading(false);
  };

  useEffect(() => {
    checkAllServices();
  }, []);

  const handleTestTtsPlay = async () => {
    if (!ttsSampleText.trim()) return;
    setTtsError('');
    setTtsPlaying(true);
    try {
      const res = await generateSpeechApi({ text: ttsSampleText });
      if (res?.audioUrl) {
        setTtsAudioUrl(res.audioUrl);
        const audio = new Audio(res.audioUrl);
        audio.onended = () => setTtsPlaying(false);
        audio.onerror = () => {
          setTtsError('Không phát được tệp âm thanh từ dịch vụ TTS.');
          setTtsPlaying(false);
        };
        await audio.play();
      }
    } catch (err) {
      setTtsError(apiErrorMessage(err, 'Không thể phát thử nghiệm dịch vụ giọng đọc.'));
      setTtsPlaying(false);
    }
  };

  const allHealthy = Object.values(statuses).every(s => s.status === 'online');
  const onlineCount = Object.values(statuses).filter(s => s.status === 'online').length;

  return (
    <section
      style={{
        background: 'var(--color-paper-card)',
        border: '1px solid var(--color-paper-border)',
        borderRadius: '14px',
        padding: '24px',
        marginBottom: '24px',
        boxShadow: 'var(--shadow-sm)'
      }}
    >
      {/* Header Bar */}
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: '16px', marginBottom: '20px' }}>
        <div>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '4px' }}>
            <span
              style={{
                display: 'inline-block',
                width: '8px',
                height: '8px',
                borderRadius: '50%',
                background: allHealthy ? '#16A34A' : onlineCount > 0 ? '#EAB308' : '#DC2626'
              }}
            />
            <span style={{ fontSize: '0.72rem', letterSpacing: '0.1em', textTransform: 'uppercase', color: 'var(--color-burgundy-800)', fontWeight: '700' }}>
              KIỂM TRA HỆ THỐNG TRỰC TIẾP · ARCHITECTURE MONITOR
            </span>
          </div>
          <h2 style={{ fontSize: '1.35rem', fontWeight: '700', color: 'var(--color-burgundy-900)', margin: 0 }} className="font-serif">
            Trung tâm Giám sát Kết nối Cụm Microservices AI & Backend
          </h2>
          <p style={{ fontSize: '0.825rem', color: 'var(--color-charcoal-600)', margin: '4px 0 0' }}>
            Theo dõi trạng thái thời gian thực của các dịch vụ AI (TTS, Vision, 3D Scan) và Backend trung tâm.
          </p>
        </div>

        <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
          {lastCheck && (
            <span style={{ fontSize: '0.75rem', color: 'var(--color-charcoal-500)', fontVariantNumeric: 'tabular-nums' }}>
              Kiểm tra lúc: {lastCheck}
            </span>
          )}
          <button
            type="button"
            className="btn btn-secondary btn-sm"
            onClick={checkAllServices}
            disabled={loading}
            style={{ display: 'flex', alignItems: 'center', gap: '6px', background: '#FFF' }}
          >
            <RefreshCw size={14} className={loading ? 'animate-spin' : ''} />
            <span>{loading ? 'Đang kiểm tra...' : 'Kiểm tra kết nối lại'}</span>
          </button>
        </div>
      </div>

      {/* Tabs */}
      <div style={{ display: 'flex', gap: '8px', marginBottom: '18px', borderBottom: '1px solid var(--color-paper-border)', paddingBottom: '12px' }}>
        <button
          type="button"
          onClick={() => setActiveTab('overview')}
          style={{
            background: activeTab === 'overview' ? 'var(--color-burgundy-700)' : '#FFFFFF',
            color: activeTab === 'overview' ? '#FFFFFF' : 'var(--color-charcoal-700)',
            border: activeTab === 'overview' ? '1px solid var(--color-burgundy-800)' : '1px solid var(--color-paper-border)',
            padding: '7px 16px',
            borderRadius: '8px',
            fontSize: '0.8125rem',
            fontWeight: '600',
            cursor: 'pointer',
            transition: 'all var(--transition-fast)'
          }}
        >
          Trạng thái 4 cụm dịch vụ ({onlineCount}/4 đang hoạt động)
        </button>
        <button
          type="button"
          onClick={() => setActiveTab('interactive_test')}
          style={{
            background: activeTab === 'interactive_test' ? 'var(--color-burgundy-700)' : '#FFFFFF',
            color: activeTab === 'interactive_test' ? '#FFFFFF' : 'var(--color-charcoal-700)',
            border: activeTab === 'interactive_test' ? '1px solid var(--color-burgundy-800)' : '1px solid var(--color-paper-border)',
            padding: '7px 16px',
            borderRadius: '8px',
            fontSize: '0.8125rem',
            fontWeight: '600',
            cursor: 'pointer',
            transition: 'all var(--transition-fast)'
          }}
        >
          Thử nghiệm dịch vụ giọng đọc trực tiếp
        </button>
      </div>

      {activeTab === 'overview' ? (
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(240px, 1fr))', gap: '16px' }}>
          {[
            { key: 'tts', label: 'Dịch vụ Giọng đọc AI (TTS)', Icon: Headphones, data: statuses.tts },
            { key: 'vision', label: 'Dịch vụ Thị giác AI (Vision)', Icon: Eye, data: statuses.vision },
            { key: 'scan', label: 'Dịch vụ Quét 3D', Icon: Box, data: statuses.scan },
            { key: 'backend', label: 'Máy chủ API Trung tâm', Icon: Server, data: statuses.backend }
          ].map(({ key, label, Icon, data }) => {
            const isOnline = data.status === 'online';
            return (
              <div
                key={key}
                style={{
                  background: '#FFFFFF',
                  border: '1px solid var(--color-paper-border)',
                  borderTop: `3px solid ${isOnline ? 'var(--color-success)' : 'var(--color-danger)'}`,
                  boxShadow: 'var(--shadow-sm)',
                  borderRadius: '8px',
                  padding: '16px'
                }}
              >
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', marginBottom: '10px', gap: '8px' }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
                    <Icon size={20} color="var(--color-burgundy-800)" />
                    <strong style={{ fontSize: '0.9rem', color: 'var(--color-charcoal-900)' }}>{label}</strong>
                  </div>
                  <span
                    style={{
                      fontSize: '0.7rem',
                      fontWeight: '700',
                      padding: '3px 8px',
                      borderRadius: '12px',
                      whiteSpace: 'nowrap',
                      background: isOnline ? '#DCFCE7' : '#FEE2E2',
                      color: isOnline ? '#166534' : '#991B1B'
                    }}
                  >
                    {isOnline ? '● Hoạt động' : '○ Mất kết nối'}
                  </span>
                </div>
                <p style={{ fontSize: '0.78rem', color: 'var(--color-charcoal-600)', margin: '0 0 10px', minHeight: '36px' }}>
                  {data.details}
                </p>
                <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: '0.75rem', color: 'var(--color-charcoal-500)', borderTop: '1px solid var(--color-paper-border)', paddingTop: '8px' }}>
                  <span>Độ trễ phản hồi:</span>
                  <strong style={{ fontVariantNumeric: 'tabular-nums', color: isOnline ? '#16A34A' : '#64748B' }}>
                    {data.latency} ms
                  </strong>
                </div>
              </div>
            );
          })}
        </div>
      ) : (
        /* Interactive Diagnostic Test Area */
        <div style={{ background: '#FFFFFF', borderRadius: '12px', padding: '20px', border: '1px solid var(--color-paper-border)', boxShadow: 'var(--shadow-sm)' }}>
          <strong style={{ fontSize: '0.9rem', color: 'var(--color-burgundy-900)', display: 'block', marginBottom: '10px' }}>
            Thử nghiệm Trực tiếp Giọng đọc Tiếng Việt (TTS)
          </strong>
          {ttsError && <div style={{ marginBottom: '10px' }}><ErrorNotice>{ttsError}</ErrorNotice></div>}
          <div style={{ display: 'flex', gap: '10px', flexWrap: 'wrap' }}>
            <input
              type="text"
              className="form-input"
              value={ttsSampleText}
              onChange={(e) => setTtsSampleText(e.target.value)}
              placeholder="Nhập câu tiếng Việt để thử nghiệm âm thanh..."
              style={{ flex: 1, minWidth: '280px', fontSize: '0.85rem' }}
            />
            <button
              type="button"
              className="btn btn-primary btn-sm"
              onClick={handleTestTtsPlay}
              disabled={ttsPlaying}
              style={{ display: 'flex', alignItems: 'center', gap: '6px' }}
            >
              <Volume2 size={16} />
              <span>{ttsPlaying ? 'Đang tổng hợp & phát...' : 'Phát âm thanh'}</span>
            </button>
          </div>
          {ttsAudioUrl && (
            <div style={{ marginTop: '12px', fontSize: '0.78rem', color: '#166534', background: '#F0FDF4', padding: '8px 12px', borderRadius: '6px', border: '1px solid #BBF7D0' }}>
              ✓ Đã nhận dữ liệu âm thanh WAV từ dịch vụ TTS thành công.
            </div>
          )}
        </div>
      )}
    </section>
  );
}
