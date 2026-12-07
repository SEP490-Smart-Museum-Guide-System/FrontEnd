import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Volume2, RefreshCw, Play, Pause, Sparkles, X } from 'lucide-react';
import { createSpeechPreview } from '../../services/speechPreviewApi.js';

const WAVE_DELAYS = [0.1, 0.35, 0.2, 0.5, 0.15, 0.4, 0.25, 0.6, 0.3, 0.45, 0.2, 0.55, 0.1, 0.35, 0.5, 0.25];

// Parent remounts this player when the edited script/artifact changes.
export default function NarrationPreview({
  artifactId,
  text,
  languageCode = 'vi',
  audioBlob = null,
  externalError = '',
  existingAudioNote = '',
  disabled = false,
  active = true,
  onAudioGenerated,
}) {
  const voiceLabel = languageCode === 'en' ? 'tiếng Anh' : 'tiếng Việt';
  const hasText = Boolean(text && text.trim());
  const [blobEntry, setBlobEntry] = useState({ blob: null, url: '' });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [playing, setPlaying] = useState(false);
  const [speed, setSpeed] = useState(1);
  const audio = useRef(null);
  const request = useRef(null);
  const url = audioBlob && blobEntry.blob === audioBlob ? blobEntry.url : '';

  const setAudio = useCallback(element => {
    if (audio.current && audio.current !== element) audio.current.pause();
    audio.current = element;
  }, []);

  useEffect(() => () => {
    request.current?.abort();
    audio.current?.pause();
  }, []);

  useEffect(() => {
    if (!audioBlob) {
      audio.current?.pause();
      return undefined;
    }
    const objectUrl = URL.createObjectURL(audioBlob);
    const frame = requestAnimationFrame(() => setBlobEntry({ blob: audioBlob, url: objectUrl }));
    return () => {
      cancelAnimationFrame(frame);
      URL.revokeObjectURL(objectUrl);
    };
  }, [audioBlob]);

  useEffect(() => {
    if (!active && audio.current && !audio.current.paused) {
      audio.current.pause();
    }
  }, [active]);

  async function generate() {
    if (busy || disabled || !hasText) return;
    const controller = new AbortController();
    request.current = controller;
    setBusy(true);
    setError('');
    try {
      const blob = await createSpeechPreview(artifactId, text, controller.signal, languageCode);
      if (controller.signal.aborted) return;
      onAudioGenerated?.(blob);
    } catch (e) {
      if (!controller.signal.aborted) {
        setError(e.name === 'TimeoutError' ? 'Tạo giọng đọc quá lâu. Vui lòng thử lại.' : e.message);
      }
    } finally {
      if (!controller.signal.aborted) setBusy(false);
    }
  }

  async function toggle() {
    if (!audio.current) return;
    setError('');
    try {
      if (audio.current.paused) {
        audio.current.playbackRate = speed;
        await audio.current.play();
      } else {
        audio.current.pause();
      }
    } catch {
      setError('Chưa phát được âm thanh. Hãy nhấn Phát để thử lại.');
    }
  }

  const Wrapper = hasText ? 'section' : 'div';
  const wrapperProps = hasText
    ? { 'aria-label': 'Nghe bản thuyết minh', className: 'studio-tts-box' }
    : { className: 'studio-tts-box is-empty' };

  return (
    <Wrapper {...wrapperProps}>
      <div className="studio-tts-head">
        <div className="studio-tts-title-group">
          <span className="studio-tts-icon" aria-hidden="true"><Volume2 size={16} /></span>
          <div className="studio-tts-copy">
            <h3 className="studio-tts-title">Giọng đọc TTS ({voiceLabel})</h3>
            <p className="studio-tts-desc">
              {!hasText
                ? `Nhập hoặc nạp nội dung thuyết minh ở trên để tạo giọng đọc ${voiceLabel}.`
                : existingAudioNote && !url
                  ? existingAudioNote
                  : `Đọc đúng văn bản đang chỉnh sửa. Bản WAV sẽ tự động đính kèm khi gửi kiểm duyệt.`}
            </p>
          </div>
        </div>

        {!url && !busy && (
          <button
            type="button"
            className={`btn btn-sm ${hasText ? 'btn-secondary studio-tts-gen-btn' : 'btn-secondary'}`}
            disabled={disabled || !hasText}
            onClick={generate}
          >
            <Volume2 size={15} /> {externalError || error ? 'Tạo lại audio' : 'Tạo giọng đọc'}
          </button>
        )}
      </div>

      {busy && (
        <div role="status" className="studio-tts-loading">
          <div className="studio-tts-loading-head">
            <div className="studio-tts-loading-title">
              <Sparkles size={15} className="spin-animation" />
              <span>Đang tổng hợp giọng đọc {voiceLabel}…</span>
            </div>
            <button
              type="button"
              className="btn btn-secondary btn-sm studio-tts-cancel"
              onClick={() => request.current?.abort()}
            >
              <X size={13} /> Hủy
            </button>
          </div>

          <div className="studio-tts-waves" aria-hidden="true">
            {WAVE_DELAYS.map((delay, idx) => (
              <span key={idx} style={{ animationDelay: `${delay}s` }} />
            ))}
          </div>

          <div className="studio-tts-loading-foot">
            <span>Đang chuẩn bị dải âm học &amp; ngữ điệu {voiceLabel}…</span>
            <span>TTS WAV</span>
          </div>
        </div>
      )}

      {url && (
        <div className="studio-tts-player">
          <audio
            ref={setAudio}
            aria-label={`Bản đọc ${voiceLabel}`}
            src={url}
            controls
            controlsList="nodownload"
            preload="metadata"
            style={{ width: '100%', height: 36 }}
            onPlay={() => setPlaying(true)}
            onPause={() => setPlaying(false)}
            onEnded={() => setPlaying(false)}
            onError={() => {
              setPlaying(false);
              setError('Không phát được âm thanh. Hãy tạo lại bản đọc hoặc kiểm tra kết nối.');
            }}
          />
          <div className="studio-tts-controls">
            <button type="button" className="btn btn-primary btn-sm" onClick={toggle}>
              {playing ? <Pause size={14} /> : <Play size={14} />}
              {playing ? 'Tạm dừng bản đọc' : 'Phát bản đọc'}
            </button>
            <label className="studio-tts-speed">
              <span>Tốc độ đọc</span>
              <select
                aria-label="Tốc độ nghe bản nháp"
                className="form-select"
                value={speed}
                onChange={e => {
                  const value = Number(e.target.value);
                  setSpeed(value);
                  if (audio.current) audio.current.playbackRate = value;
                }}
              >
                <option value={0.75}>0,75×</option>
                <option value={1}>1×</option>
                <option value={1.25}>1,25×</option>
              </select>
            </label>
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              disabled={disabled || busy || !hasText}
              onClick={generate}
            >
              <RefreshCw size={13} /> {error ? 'Tạo lại bản đọc' : 'Tạo lại'}
            </button>
          </div>
        </div>
      )}

      {(error || externalError) && (
        <p role="alert" className="studio-tts-error">{error || externalError}</p>
      )}
    </Wrapper>
  );
}
