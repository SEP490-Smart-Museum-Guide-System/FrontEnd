import test from 'node:test';
import assert from 'node:assert/strict';
import { containsPoint, validOutline, placementIssue } from '../src/components/indoor_maps/roomZones.js';

const points = [[0,0],[.6,0],[.6,.4],[.4,.4],[.4,.8],[0,.8]].map(([x,y]) => ({x,y}));
test('concave rooms accept their wall and exclude their cutout', () => {
  assert.ok(validOutline(points));
  assert.ok(containsPoint(points, {x:.4, y:.7}));
  assert.equal(containsPoint(points, {x:.5, y:.6}), false);
  assert.equal(validOutline([points[0],points[2],points[1],points[4]]), false);
  assert.equal(validOutline([points[0],points[1],points[0]]), false);
});

test('wrong room or floor blocks publication, missing evidence is advisory', () => {
  const artifact = {name:'Bình', galleryId:1, galleryName:'A', floorId:2};
  const pin = {type:'artifact', x:.3, y:.3};
  const check = (zones, floorId = 2) => placementIssue(pin, artifact, zones, floorId, []);
  assert.equal(check([{galleryId:1, points}]), null);
  assert.ok(check([{galleryId:2, points}]).blocked);
  assert.ok(check([], 3).blocked);
  assert.ok(!check([]).blocked);
  pin.x = .9;
  assert.ok(check([{galleryId:1, points}]).blocked);
});
