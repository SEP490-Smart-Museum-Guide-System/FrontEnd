function side(a, b, p) {
  const cross = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x);
  return Math.abs(cross) <= 1e-12 ? 0 : Math.sign(cross);
}

function onSegment(a, b, p) {
  return side(a, b, p) === 0 &&
    p.x >= Math.min(a.x, b.x) - 1e-12 && p.x <= Math.max(a.x, b.x) + 1e-12 &&
    p.y >= Math.min(a.y, b.y) - 1e-12 && p.y <= Math.max(a.y, b.y) + 1e-12;
}

export function validOutline(points) {
  if (points.length < 3 || points.length > 128) return false;
  const at = i => points[i % points.length];
  for (let i = 0; i < points.length; i++) {
    const a = at(i), b = at(i + 1), next = at(i + 2);
    if (onSegment(a, b, next) || onSegment(b, next, a)) return false;
    for (let j = i + 2; j < points.length; j++) {
      if (i === 0 && j === points.length - 1) continue;
      const c = at(j), d = at(j + 1);
      if ((side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0) ||
          onSegment(a, b, c) || onSegment(a, b, d) || onSegment(c, d, a) || onSegment(c, d, b)) return false;
    }
  }
  return true;
}

export function containsPoint(points, p) {
  let inside = false;
  for (let i = 0, j = points.length - 1; i < points.length; j = i++) {
    const a = points[j], b = points[i];
    if (onSegment(a, b, p)) return true;
    if ((a.y > p.y) !== (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x)
      inside = !inside;
  }
  return inside;
}

export function placementIssue(pin, artifact, zones, floorId, galleries) {
  if (pin.type !== 'artifact' || !artifact) return null;
  if (!artifact.galleryId) return { text: `${artifact.name} chưa được phân phòng trong hồ sơ.` };
  const room = artifact.galleryName || `#${artifact.galleryId}`;
  if (floorId && artifact.floorId !== floorId)
    return { blocked: true, text: `${artifact.name} thuộc phòng ${room} ở tầng khác.` };
  const expected = zones.find(z => z.galleryId === artifact.galleryId);
  if (expected && containsPoint(expected.points, pin)) return null;
  const other = zones.find(z => containsPoint(z.points, pin));
  if (other) {
    const actual = galleries.find(g => g.id === other.galleryId)?.name || `#${other.galleryId}`;
    return { blocked: true, text: `${artifact.name} thuộc phòng ${room}, đang được đặt trong phòng ${actual}.` };
  }
  if (expected) return { blocked: true, text: `${artifact.name} đang nằm ngoài đường bao phòng ${room}.` };
  return { text: `Chưa thể kiểm tra ${artifact.name}. Hãy khoanh vùng phòng ${room}.` };
}
