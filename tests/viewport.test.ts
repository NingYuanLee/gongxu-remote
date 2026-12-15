import test from 'node:test';
import assert from 'node:assert/strict';
import { ViewportModel } from '../entry/src/main/ets/engine/ViewportModel';

function model(viewW: number, viewH: number, remoteW: number, remoteH: number): ViewportModel {
  const v = new ViewportModel();
  v.setRemoteSize(remoteW, remoteH);
  v.setViewSize(viewW, viewH);
  return v;
}

test('fit letterboxes the picture and the centre maps to the remote centre', () => {
  const v = model(1000, 500, 1920, 1080);
  assert.ok(Math.abs(v.fitScale - Math.min(1000 / 1920, 500 / 1080)) < 1e-12);
  const rect = v.contentRect;
  assert.ok(rect.left > 0, 'pillar box on the left');
  assert.ok(Math.abs((rect.right - rect.left) - 1920 * v.scale) < 1e-6);
  assert.ok(Math.abs((rect.left + rect.right) / 2 - 500) < 1e-6);
  const centre = v.localToRemote(500, 250);
  assert.equal(centre.inside, true);
  assert.ok(Math.abs(centre.x - 960) <= 1);
  assert.ok(Math.abs(centre.y - 540) <= 1);
});

test('a point outside the picture is reported outside and clamped to the desktop edge', () => {
  const v = model(1000, 500, 1000, 1000);
  const outside = v.localToRemote(100, 100);
  assert.equal(outside.inside, false);
  assert.equal(outside.x, 0);
  assert.equal(outside.y, 200);
});

test('zoomAbout keeps the remote point under the pivot fixed', () => {
  const v = model(1000, 500, 2000, 1000);
  const before = v.localToRemote(300, 200);
  v.zoomAbout(2, 300, 200);
  const after = v.localToRemote(300, 200);
  assert.equal(v.zoom, 2);
  assert.equal(after.x, before.x);
  assert.equal(after.y, before.y);
});

test('zoom is clamped and pan stays inside the picture bounds', () => {
  const v = model(1000, 500, 2000, 1000);
  v.zoomAbout(100, 500, 250);
  assert.equal(v.zoom, v.maxZoom);
  v.zoomAbout(0.001, 500, 250);
  assert.equal(v.zoom, v.minZoom);
  v.zoomAbout(2, 500, 250);
  v.panBy(100000, 0);
  assert.ok(v.contentRect.left <= 1e-6);
  v.panBy(-100000, 0);
  assert.ok(v.contentRect.right >= 1000 - 1e-6);
  v.resetZoom();
  assert.equal(v.zoom, 1);
  assert.equal(v.panX, 0);
  assert.equal(v.panY, 0);
});

test('corners round-trip after zoom and pan', () => {
  const v = model(1000, 500, 2000, 1000);
  v.zoomAbout(3, 500, 250);
  v.panBy(-200, -100);
  const topLeft = v.remoteToLocal(0, 0);
  const backTopLeft = v.localToRemote(topLeft.x, topLeft.y);
  assert.equal(backTopLeft.x, 0);
  assert.equal(backTopLeft.y, 0);
  const bottomRight = v.remoteToLocal(1999, 999);
  const backBottomRight = v.localToRemote(bottomRight.x, bottomRight.y);
  assert.equal(backBottomRight.x, 1999);
  assert.equal(backBottomRight.y, 999);
});

test('a display with an origin maps into the peer desktop space', () => {
  const v = new ViewportModel();
  v.setRemoteSize(1920, 1080, 1920, 0);
  v.setViewSize(1000, 500);
  const centre = v.localToRemote(500, 250);
  assert.equal(centre.inside, true);
  assert.ok(Math.abs(centre.x - (1920 + 960)) <= 1);
  assert.ok(Math.abs(centre.y - 540) <= 1);
  const topLeft = v.remoteToLocal(1920, 0);
  const back = v.localToRemote(topLeft.x, topLeft.y);
  assert.ok(Math.abs(back.x - 1920) <= 1);
  assert.ok(Math.abs(back.y - 0) <= 1);
});

test('zoomAbout keeps the remote point under the pivot fixed on a display with an origin', () => {
  const v = new ViewportModel();
  v.setRemoteSize(2000, 1000, -2000, 0);
  v.setViewSize(1000, 500);
  const before = v.localToRemote(300, 200);
  v.zoomAbout(2, 300, 200);
  const after = v.localToRemote(300, 200);
  assert.equal(after.x, before.x);
  assert.equal(after.y, before.y);
  assert.ok(before.x < 0, 'a monitor left of the primary one has negative coordinates');
});

test('the picture border itself is inside and a fraction outside is not', () => {
  const v = model(1000, 500, 1000, 500);
  const rect = v.contentRect;
  const corner = v.localToRemote(rect.right, rect.bottom);
  assert.equal(corner.inside, true);
  assert.equal(corner.x, 999);
  assert.equal(corner.y, 499);
  assert.equal(v.localToRemote(rect.right + 0.5, rect.bottom).inside, false);
  assert.equal(v.localToRemote(rect.left - 0.5, rect.top).inside, false);
  assert.equal(v.localToRemote(rect.left, rect.top).inside, true);
});

test('pan is pinned on the axis that still has spare room', () => {
  const v = model(1000, 500, 800, 1000);
  v.zoomAbout(2, 500, 250);
  const rect = v.contentRect;
  assert.ok(rect.bottom - rect.top > 500, 'zoomed in, the picture is taller than the view');
  assert.ok(rect.right - rect.left < 1000, 'the picture is still narrower than the view');
  v.panBy(-100000, -100000);
  assert.equal(v.panX, 0, 'a pan on a fitting axis is ignored');
  assert.ok(v.contentRect.bottom >= 500 - 1e-6);
  assert.ok(Math.abs((v.contentRect.left + v.contentRect.right) / 2 - 500) < 1e-6, 'the narrow axis stays centred');
});

test('zooming back out re-centres the picture and clears the pan', () => {
  const v = model(1000, 500, 2000, 1000);
  v.zoomAbout(3, 500, 250);
  v.panBy(-300, -150);
  v.zoomAbout(1 / 3, 500, 250);
  assert.equal(v.zoom, 1);
  assert.ok(Math.abs(v.panX) < 1e-6);
  assert.ok(Math.abs(v.panY) < 1e-6);
  const centre = v.localToRemote(500, 250);
  assert.equal(centre.x, 1000);
  assert.equal(centre.y, 500);
  assert.equal(centre.inside, true);
});

test('an empty viewport never produces coordinates', () => {
  const v = new ViewportModel();
  const point = v.localToRemote(10, 10);
  assert.equal(point.inside, false);
  v.zoomAbout(2, 10, 10);
  v.panBy(50, 50);
  assert.equal(v.zoom, 1);
});
