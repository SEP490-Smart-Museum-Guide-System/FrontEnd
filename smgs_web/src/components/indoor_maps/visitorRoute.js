export function visitorRoutePath(nodes, { imageWidth, imageHeight }) {
  const points = nodes.map(({ x, y }) => [x * imageWidth, y * imageHeight])
    .filter(([x, y], index, all) => index === 0 || x !== all[index - 1][0] || y !== all[index - 1][1]);
  if (points.length < 2) return '';

  const cornerLimit = Math.min(imageWidth, imageHeight) * .006;
  let path = `M ${points[0].join(' ')}`;
  for (let i = 1; i < points.length - 1; i++) {
    const [x, y] = points[i];
    const [beforeX, beforeY] = points[i - 1];
    const [afterX, afterY] = points[i + 1];
    const incoming = Math.hypot(beforeX - x, beforeY - y);
    const outgoing = Math.hypot(afterX - x, afterY - y);
    const trim = Math.min(cornerLimit, incoming * .2, outgoing * .2);
    path += ` L ${x + (beforeX - x) / incoming * trim} ${y + (beforeY - y) / incoming * trim}`;
    path += ` Q ${x} ${y} ${x + (afterX - x) / outgoing * trim} ${y + (afterY - y) / outgoing * trim}`;
  }
  return `${path} L ${points.at(-1).join(' ')}`;
}

export function visitorRoute(map, from, to, accessible) {
  const nodes = new Map(map.nodes.map(n => [n.id, n]));
  if (!nodes.has(from) || !nodes.has(to)) return null;
  const pending = new Set(nodes.keys()), distances = new Map([[from, 0]]), previous = new Map();
  const adjacency = new Map(map.nodes.map(n => [n.id, []]));
  for (const e of map.edges) {
    if (accessible && !e.isAccessible) continue;
    if (!nodes.has(e.fromNodeId) || !nodes.has(e.toNodeId)) continue;
    adjacency.get(e.fromNodeId).push(e.toNodeId);
    if (e.bidirectional) adjacency.get(e.toNodeId).push(e.fromNodeId);
  }
  while (pending.size) {
    let current, best = Infinity;
    for (const id of pending) if ((distances.get(id) ?? Infinity) < best) { current = id; best = distances.get(id); }
    if (current === undefined) return null;
    if (current === to) {
      const path = [to];
      while (path[0] !== from) path.unshift(previous.get(path[0]));
      return path.map(id => nodes.get(id));
    }
    pending.delete(current);
    for (const next of adjacency.get(current)) {
      const a = nodes.get(current), b = nodes.get(next);
      const cost = best + Math.hypot((a.x - b.x) * map.imageWidth, (a.y - b.y) * map.imageHeight);
      if (cost < (distances.get(next) ?? Infinity)) { distances.set(next, cost); previous.set(next, current); }
    }
  }
  return null;
}
