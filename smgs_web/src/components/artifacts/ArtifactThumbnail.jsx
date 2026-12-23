import React, { useEffect, useState } from 'react';
import { getAuthToken } from '../../services/auth';
import { artifactImageUrl } from '../../services/mediaApi';

const ARTIFACT_IMAGE_PLACEHOLDER = '/assets/images/placeholder.svg';

export default function ArtifactThumbnail({ src, alt, style }) {
  const [displaySrc, setDisplaySrc] = useState(ARTIFACT_IMAGE_PLACEHOLDER);

  useEffect(() => {
    if (!src) {
      setDisplaySrc(ARTIFACT_IMAGE_PLACEHOLDER);
      return;
    }

    let objectUrl;
    const controller = new AbortController();
    const imageUrl = artifactImageUrl(src, window.location.origin);
    const token = imageUrl && getAuthToken();
    if (!token) {
      setDisplaySrc(imageUrl || src);
      return () => controller.abort();
    }

    setDisplaySrc(ARTIFACT_IMAGE_PLACEHOLDER);
    fetch(imageUrl, {
      headers: { Accept: 'image/*', Authorization: `Bearer ${token}` },
      signal: controller.signal,
    })
      .then(response => {
        if (!response.ok) throw new Error(`Ảnh hiện vật không tải được (${response.status}).`);
        return response.blob();
      })
      .then(blob => {
        if (controller.signal.aborted) return;
        if (!blob.type.startsWith('image/')) throw new Error('Phản hồi ảnh hiện vật không hợp lệ.');
        objectUrl = URL.createObjectURL(blob);
        setDisplaySrc(objectUrl);
      })
      .catch(() => {
        if (!controller.signal.aborted) setDisplaySrc(ARTIFACT_IMAGE_PLACEHOLDER);
      });

    return () => {
      controller.abort();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [src]);

  return <img src={displaySrc} alt={alt} style={style} onError={event => { if (event.currentTarget.getAttribute('src') !== ARTIFACT_IMAGE_PLACEHOLDER) event.currentTarget.src = ARTIFACT_IMAGE_PLACEHOLDER; }} />;
}
