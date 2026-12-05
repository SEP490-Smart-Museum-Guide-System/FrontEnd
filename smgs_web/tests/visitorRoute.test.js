import test from 'node:test';
import assert from 'node:assert/strict';
import { visitorRoute, visitorRoutePath } from '../src/components/indoor_maps/visitorRoute.js';
// Minimal graph fixture lives only in the test bundle.
const visitorDemo = {
  imageWidth: 100, imageHeight: 100,
  nodes: [{ id: 'entry', x: 0, y: 0 }, { id: 'center', x: .5, y: .5 }, { id: 'left', x: 0, y: 1 }],
  edges: [{ fromNodeId: 'entry', toNodeId: 'center', bidirectional: true, isAccessible: true }, { fromNodeId: 'center', toNodeId: 'left', bidirectional: true, isAccessible: true }],
};
test('visitor routes respect direction, accessibility, shared destinations and missing nodes', () => {
  assert.deepEqual(visitorRoute(visitorDemo, 'entry', 'left', true).map(n => n.id), ['entry','center','left']);
  assert.deepEqual(visitorRoute(visitorDemo, 'left', 'left', false).map(n => n.id), ['left']);
  assert.equal(visitorRoute(visitorDemo, 'missing', 'left', false), null);
  const oneWay = {...visitorDemo, edges: visitorDemo.edges.map(e => ({...e,bidirectional:false,isAccessible:false}))};
  assert.equal(visitorRoute(oneWay, 'left', 'entry', false), null);
  assert.equal(visitorRoute(oneWay, 'entry', 'left', true), null);
  assert.equal(visitorRoute(oneWay, 'entry', 'left', false).length, 3);
});

test('route drawing rounds corners locally and keeps the original endpoints', () => {
  const map = { imageWidth: 1000, imageHeight: 1000 };
  const nodes = [{ x: 0, y: 0 }, { x: .1, y: 0 }, { x: .1, y: .1 }];
  assert.equal(visitorRoutePath(nodes, map), 'M 0 0 L 94 0 Q 100 0 100 6 L 100 100');
  assert.equal(visitorRoutePath(nodes.slice(0, 2), map), 'M 0 0 L 100 0');
  assert.equal(visitorRoutePath([nodes[0], ...nodes], map), visitorRoutePath(nodes, map));
  assert.equal(visitorRoutePath(nodes.slice(0, 1), map), '');
});
