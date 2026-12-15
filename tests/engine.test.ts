import test from 'node:test';
import assert from 'node:assert/strict';
import { InteractionEngine, describeEvent } from '../entry/src/main/ets/engine/InteractionEngine';
import type { InputSink, LogicalInputEvent } from '../entry/src/main/ets/engine/InputTypes';
import type { SideKeyId } from '../entry/src/main/ets/engine/SideKeys';
import { ViewportModel } from '../entry/src/main/ets/engine/ViewportModel';

class RecordingSink implements InputSink {
  events: LogicalInputEvent[] = [];
  send(event: LogicalInputEvent): void {
    this.events.push(event);
  }
  log(): string[] {
    return this.events.map(describeEvent);
  }
  clear(): void {
    this.events.length = 0;
  }
}

interface Harness {
  engine: InteractionEngine;
  sink: RecordingSink;
  viewport: ViewportModel;
  setConnected: (value: boolean) => void;
}

/** View 1000x500 over remote 2000x1000: fit scale 0.5, content fills the view, local (x,y) -> remote (2x,2y). */
function harness(): Harness {
  const sink = new RecordingSink();
  const viewport = new ViewportModel();
  viewport.setRemoteSize(2000, 1000);
  viewport.setViewSize(1000, 500);
  let connected = true;
  const engine = new InteractionEngine({
    sink: sink,
    canSend: () => connected,
    viewport: viewport,
    dragDelayMs: 0
  });

  engine.setPointerMode('absolute');
  return {
    engine: engine,
    sink: sink,
    viewport: viewport,
    setConnected: (value: boolean) => {
      connected = value;
    }
  };
}

function tap(h: Harness, x: number, y: number, id: number): void {
  h.engine.desktopDown({ id: id, x: x, y: y });
  h.engine.desktopUp({ id: id, x: x, y: y });
}

function keyTap(h: Harness, key: SideKeyId, id: number, inside: boolean = true): void {
  h.engine.sideKeyDown(key, id);
  h.engine.sideKeyUp(key, id, inside);
}

test('01 Shift held, Enter tapped once, Shift released', () => {
  const h = harness();
  h.engine.sideKeyDown('shift', 1);
  keyTap(h, 'enter', 2);
  h.engine.sideKeyUp('shift', 1, true);
  assert.deepEqual(h.sink.log(), ['ShiftDown(shift=true)', 'Enter(shift=true)', 'ShiftUp']);
});

test('01 Enter alone carries no Shift and fires exactly once', () => {
  const h = harness();
  keyTap(h, 'enter', 2);
  assert.deepEqual(h.sink.log(), ['Enter']);
});

test('02 Ctrl stays held across two taps on non-adjacent targets, then a plain tap', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  tap(h, 100, 100, 2);
  tap(h, 300, 200, 3);
  h.engine.sideKeyUp('ctrl', 1, true);
  tap(h, 200, 150, 4);
  assert.deepEqual(h.sink.log(), [
    'CtrlDown(ctrl=true)',
    'Move(200,200)', 'LeftDown', 'LeftUp',
    'Move(600,400)', 'LeftDown', 'LeftUp',
    'CtrlUp',
    'Move(400,300)', 'LeftDown', 'LeftUp'
  ]);
  assert.equal(h.viewport.zoom, 1);
  const firstDown = h.sink.events[2];
  const secondDown = h.sink.events[5];
  assert.equal(firstDown.type === 'pointerDown' && firstDown.modifiers.ctrl, true);
  assert.equal(secondDown.type === 'pointerDown' && secondDown.modifiers.ctrl, true);
});

test('03 right key alone sends nothing; a tap while it is held right-clicks the target', () => {
  const h = harness();
  h.engine.sideKeyDown('rightClick', 1);
  assert.deepEqual(h.sink.log(), []);
  tap(h, 250, 125, 2);
  h.engine.sideKeyUp('rightClick', 1, true);
  assert.deepEqual(h.sink.log(), ['Move(500,250)', 'RightDown', 'RightUp']);
  tap(h, 400, 250, 3);
  assert.deepEqual(h.sink.log().slice(3), ['Move(800,500)', 'LeftDown', 'LeftUp']);
});

test('04 the button is latched at desktop down even if the right key is released first', () => {
  const h = harness();
  h.engine.sideKeyDown('rightClick', 1);
  h.engine.desktopDown({ id: 2, x: 250, y: 125 });
  h.engine.sideKeyUp('rightClick', 1, true);
  assert.deepEqual(h.sink.log(), []);
  h.engine.desktopUp({ id: 2, x: 250, y: 125 });
  assert.deepEqual(h.sink.log(), ['Move(500,250)', 'RightDown', 'RightUp']);
  assert.equal(h.engine.isRightModeActive(), false);
});

test('04 sliding off a tap key fires nothing and leaves no held key', () => {
  const h = harness();
  h.engine.sideKeyDown('enter', 1);
  h.engine.sideKeyMove('enter', 1);
  h.engine.sideKeyUp('enter', 1, false);
  assert.deepEqual(h.sink.log(), []);
  assert.equal(h.engine.hasActiveTouches(), false);
});

test('04 cancel releases a held modifier without firing the pending tap', () => {
  const h = harness();
  h.engine.sideKeyDown('shift', 1);
  h.engine.sideKeyDown('enter', 2);
  h.engine.sideKeyCancel('enter', 2);
  h.engine.sideKeyCancel('shift', 1);
  assert.deepEqual(h.sink.log(), ['ShiftDown(shift=true)', 'ShiftUp']);
  assert.equal(h.engine.hasActiveTouches(), false);
});

test('04 touch ids are independent of the order they are reported in', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 7);
  h.engine.desktopDown({ id: 3, x: 100, y: 100 });
  h.engine.sideKeyUp('ctrl', 7, true);
  h.engine.desktopUp({ id: 3, x: 100, y: 100 });
  assert.deepEqual(h.sink.log(), ['CtrlDown(ctrl=true)', 'CtrlUp', 'Move(200,200)', 'LeftDown', 'LeftUp']);
});

test('a touch owned by a side key is never accepted by the desktop path', () => {
  const h = harness();
  h.engine.sideKeyDown('shift', 5);
  h.engine.desktopDown({ id: 5, x: 100, y: 100 });
  h.engine.desktopMove({ id: 5, x: 400, y: 400 });
  h.engine.desktopUp({ id: 5, x: 400, y: 400 });
  h.engine.sideKeyUp('shift', 5, true);
  assert.deepEqual(h.sink.log(), ['ShiftDown(shift=true)', 'ShiftUp']);
});

test('duplicate down events for the same touch id are ignored', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  h.engine.sideKeyDown('ctrl', 1);
  h.engine.sideKeyDown('enter', 2);
  h.engine.sideKeyDown('enter', 2);
  h.engine.sideKeyUp('enter', 2, true);
  h.engine.sideKeyUp('ctrl', 1, true);
  assert.deepEqual(h.sink.log(), ['CtrlDown(ctrl=true)', 'Enter(ctrl=true)', 'CtrlUp']);
});

test('a second touch id on an already held key keeps one hold', () => {
  const h = harness();
  h.engine.sideKeyDown('shift', 1);
  h.engine.sideKeyDown('shift', 2);
  h.engine.sideKeyUp('shift', 1, true);
  assert.equal(h.engine.isKeyHeld('shift'), true);
  keyTap(h, 'enter', 3);
  h.engine.sideKeyUp('shift', 2, true);
  assert.deepEqual(h.sink.log(), ['ShiftDown(shift=true)', 'Enter(shift=true)', 'ShiftUp']);
});

test('05 one desktop finger plus one side-key finger is still a single-finger tap', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  tap(h, 500, 250, 2);
  h.engine.sideKeyUp('ctrl', 1, true);
  assert.equal(h.viewport.zoom, 1);
  assert.deepEqual(h.sink.log(), ['CtrlDown(ctrl=true)', 'Move(1000,500)', 'LeftDown', 'LeftUp', 'CtrlUp']);
});

test('05 two desktop fingers pinch without sending pointer events', () => {
  const h = harness();
  h.engine.desktopDown({ id: 1, x: 400, y: 250 });
  h.engine.desktopDown({ id: 2, x: 600, y: 250 });
  h.engine.desktopMove({ id: 1, x: 300, y: 250 });
  h.engine.desktopMove({ id: 2, x: 700, y: 250 });
  assert.deepEqual(h.sink.log(), []);
  assert.equal(h.viewport.zoom, 2);
  h.engine.desktopUp({ id: 1, x: 300, y: 250 });
  h.engine.desktopUp({ id: 2, x: 700, y: 250 });
  assert.deepEqual(h.sink.log(), []);
});

test('05 a second finger cancels the pending tap of the first', () => {
  const h = harness();
  h.engine.desktopDown({ id: 1, x: 100, y: 100 });
  h.engine.desktopDown({ id: 2, x: 300, y: 100 });
  h.engine.desktopUp({ id: 2, x: 300, y: 100 });
  h.engine.desktopUp({ id: 1, x: 100, y: 100 });
  assert.deepEqual(h.sink.log(), []);
});

test('05 two-finger parallel drag scrolls the remote when not zoomed', () => {
  const h = harness();
  h.engine.desktopDown({ id: 1, x: 400, y: 200 });
  h.engine.desktopDown({ id: 2, x: 600, y: 200 });
  for (let step = 1; step <= 10; step++) {
    h.engine.desktopMove({ id: 1, x: 400, y: 200 + step * 12 });
    h.engine.desktopMove({ id: 2, x: 600, y: 200 + step * 12 });
  }
  assert.deepEqual(h.sink.log(), ['Wheel(0,-1)', 'Wheel(0,-1)', 'Wheel(0,-1)', 'Wheel(0,-1)']);
  h.engine.desktopUp({ id: 1, x: 400, y: 320 });
  h.engine.desktopUp({ id: 2, x: 600, y: 320 });
  assert.equal(h.sink.log().length, 4);
});

test('05 two-finger drag pans the view when zoomed and sends no remote events', () => {
  const h = harness();
  h.viewport.zoomAbout(2, 500, 250);
  h.engine.desktopDown({ id: 1, x: 400, y: 200 });
  h.engine.desktopDown({ id: 2, x: 600, y: 200 });
  for (let step = 1; step <= 5; step++) {
    h.engine.desktopMove({ id: 1, x: 400 - step * 12, y: 200 });
    h.engine.desktopMove({ id: 2, x: 600 - step * 12, y: 200 });
  }
  assert.deepEqual(h.sink.log(), []);
  assert.ok(h.viewport.panX < 0);
});

test('05 right-click after zoom and pan lands on the mapped corner', () => {
  const h = harness();
  h.viewport.zoomAbout(2, 500, 250);
  h.viewport.panBy(-200, -100);
  const rect = h.viewport.contentRect;
  h.engine.sideKeyDown('rightClick', 1);
  tap(h, rect.left, rect.top, 2);
  h.engine.sideKeyUp('rightClick', 1, true);
  assert.deepEqual(h.sink.log(), ['Move(0,0)', 'RightDown', 'RightUp']);
});

test('a tap outside the picture area sends nothing', () => {
  const h = harness();
  h.viewport.setRemoteSize(1000, 1000);
  h.viewport.setViewSize(1000, 500);
  tap(h, 100, 100, 1);
  assert.deepEqual(h.sink.log(), []);
  tap(h, 500, 250, 2);
  assert.deepEqual(h.sink.log(), ['Move(500,500)', 'LeftDown', 'LeftUp']);
});

test('drag presses at the start point, follows the finger and releases', () => {
  const h = harness();
  h.engine.desktopDown({ id: 1, x: 100, y: 100 });
  h.engine.desktopMove({ id: 1, x: 104, y: 100 });
  assert.deepEqual(h.sink.log(), []);
  h.engine.desktopMove({ id: 1, x: 200, y: 150 });
  h.engine.desktopMove({ id: 1, x: 300, y: 200 });
  h.engine.desktopUp({ id: 1, x: 300, y: 200 });
  assert.deepEqual(h.sink.log(), ['Move(200,200)', 'LeftDown', 'Move(400,300)', 'Move(600,400)', 'LeftUp']);
});

test('right-button drag keeps the right button from press to release', () => {
  const h = harness();
  h.engine.sideKeyDown('rightClick', 1);
  h.engine.desktopDown({ id: 2, x: 100, y: 100 });
  h.engine.desktopMove({ id: 2, x: 300, y: 100 });
  h.engine.sideKeyUp('rightClick', 1, true);
  h.engine.desktopMove({ id: 2, x: 500, y: 100 });
  h.engine.desktopUp({ id: 2, x: 500, y: 100 });
  assert.deepEqual(h.sink.log(), ['Move(200,200)', 'RightDown', 'Move(600,200)', 'Move(1000,200)', 'RightUp']);
});

test('a quick swipe only hovers; it never presses a button', () => {
  let clock = 0;
  const sink = new RecordingSink();
  const viewport = new ViewportModel();
  viewport.setRemoteSize(2000, 1000);
  viewport.setViewSize(1000, 500);
  const engine = new InteractionEngine({
    sink: sink,
    canSend: () => true,
    viewport: viewport,
    dragDelayMs: 250,
    now: () => clock
  });
  engine.setPointerMode('absolute');
  engine.desktopDown({ id: 1, x: 100, y: 100 });
  clock = 40;
  engine.desktopMove({ id: 1, x: 200, y: 150 });
  clock = 90;
  engine.desktopUp({ id: 1, x: 200, y: 150 });
  assert.deepEqual(sink.log(), ['Move(400,300)'], 'hover only, no click after the swipe');
});

test('holding past the delay then moving starts the drag', () => {
  let clock = 0;
  const sink = new RecordingSink();
  const viewport = new ViewportModel();
  viewport.setRemoteSize(2000, 1000);
  viewport.setViewSize(1000, 500);
  const engine = new InteractionEngine({
    sink: sink,
    canSend: () => true,
    viewport: viewport,
    dragDelayMs: 250,
    now: () => clock
  });
  engine.setPointerMode('absolute');
  engine.desktopDown({ id: 1, x: 100, y: 100 });
  clock = 300;
  engine.desktopMove({ id: 1, x: 200, y: 150 });
  clock = 340;
  engine.desktopMove({ id: 1, x: 300, y: 200 });
  clock = 380;
  engine.desktopUp({ id: 1, x: 300, y: 200 });
  assert.deepEqual(sink.log(), [
    'Move(200,200)', 'LeftDown', 'Move(400,300)', 'Move(600,400)', 'LeftUp'
  ]);
});

test('a short press without moving is still a tap under the drag delay', () => {
  let clock = 0;
  const sink = new RecordingSink();
  const viewport = new ViewportModel();
  viewport.setRemoteSize(2000, 1000);
  viewport.setViewSize(1000, 500);
  const engine = new InteractionEngine({
    sink: sink,
    canSend: () => true,
    viewport: viewport,
    dragDelayMs: 250,
    now: () => clock
  });
  engine.setPointerMode('absolute');
  engine.desktopDown({ id: 1, x: 100, y: 100 });
  clock = 120;
  engine.desktopUp({ id: 1, x: 101, y: 100 });
  assert.deepEqual(sink.log(), ['Move(202,200)', 'LeftDown', 'LeftUp']);
});

test('07 releaseAll while a modifier and a drag are active sends the matching releases', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  h.engine.desktopDown({ id: 2, x: 100, y: 100 });
  h.engine.desktopMove({ id: 2, x: 300, y: 300 });
  h.sink.clear();
  h.engine.releaseAll('background');
  assert.deepEqual(h.sink.log(), ['LeftUp', 'CtrlUp(ctrl=true)']);
  assert.equal(h.engine.hasActiveTouches(), false);
  assert.equal(h.engine.isKeyHeld('ctrl'), false);
  keyTap(h, 'enter', 3);
  assert.deepEqual(h.sink.log().slice(2), ['Enter']);
});

test('07 releaseAll after a disconnect sends nothing and clears local state', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  h.engine.desktopDown({ id: 2, x: 100, y: 100 });
  h.engine.desktopMove({ id: 2, x: 300, y: 300 });
  h.sink.clear();
  h.setConnected(false);
  h.engine.releaseAll('disconnect');
  assert.deepEqual(h.sink.log(), []);
  assert.equal(h.engine.isKeyHeld('ctrl'), false);
  assert.equal(h.engine.hasActiveTouches(), false);
});

test('nothing is sent while the session is not connected or is view-only', () => {
  const h = harness();
  h.setConnected(false);
  h.engine.sideKeyDown('shift', 1);
  keyTap(h, 'enter', 2);
  h.engine.sideKeyUp('shift', 1, true);
  tap(h, 100, 100, 3);
  assert.deepEqual(h.sink.log(), []);
  assert.equal(h.engine.isKeyHeld('shift'), false);
});

test('07 revoking the keyboard permission mid-drag drops the drag locally without a release', () => {
  const h = harness();
  h.engine.desktopDown({ id: 1, x: 100, y: 100 });
  h.engine.desktopMove({ id: 1, x: 300, y: 200 });
  assert.deepEqual(h.sink.log(), ['Move(200,200)', 'LeftDown', 'Move(600,400)']);
  h.sink.clear();
  h.setConnected(false);
  h.engine.desktopMove({ id: 1, x: 400, y: 250 });
  h.engine.desktopUp({ id: 1, x: 400, y: 250 });
  assert.deepEqual(h.sink.log(), []);
  assert.equal(h.engine.hasActiveTouches(), false);
  h.setConnected(true);
  h.engine.releaseAll('cancel');
  assert.deepEqual(h.sink.log(), [], 'nothing is replayed when control comes back');
});

test('07 a held modifier is released locally when the permission is revoked, not remotely', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  h.sink.clear();
  h.setConnected(false);
  h.engine.releaseAll('cancel');
  assert.deepEqual(h.sink.log(), []);
  assert.equal(h.engine.isKeyHeld('ctrl'), false);
});

test('07 a drag started in read-only mode never starts after control returns', () => {
  const h = harness();
  h.setConnected(false);
  h.engine.desktopDown({ id: 1, x: 100, y: 100 });
  h.engine.desktopMove({ id: 1, x: 300, y: 200 });
  h.engine.desktopUp({ id: 1, x: 300, y: 200 });
  h.setConnected(true);
  assert.deepEqual(h.sink.log(), []);
  tap(h, 100, 100, 2);
  assert.deepEqual(h.sink.log(), ['Move(200,200)', 'LeftDown', 'LeftUp']);
});

test('07 committed text is dropped while read-only', () => {
  const h = harness();
  h.setConnected(false);
  h.engine.sendText('测试');
  h.setConnected(true);
  assert.deepEqual(h.sink.log(), []);
});

test('a tap exactly on the picture border is inside and maps to the last remote pixel', () => {
  const h = harness();
  const rect = h.viewport.contentRect;
  tap(h, rect.right, rect.bottom, 1);
  assert.deepEqual(h.sink.log(), ['Move(1999,999)', 'LeftDown', 'LeftUp']);
  h.sink.clear();
  tap(h, rect.right + 0.5, rect.bottom, 2);
  assert.deepEqual(h.sink.log(), [], 'half a pixel outside the picture is dropped');
});

test('a drag that slides off the picture keeps the pointer on the desktop edge', () => {
  const h = harness();
  h.engine.desktopDown({ id: 1, x: 900, y: 450 });
  h.engine.desktopMove({ id: 1, x: 5000, y: 5000 });
  h.engine.desktopMove({ id: 1, x: -5000, y: -5000 });
  h.engine.desktopUp({ id: 1, x: -5000, y: -5000 });
  assert.deepEqual(h.sink.log(), [
    'Move(1800,900)', 'LeftDown',
    'Move(1999,999)',
    'Move(0,0)',
    'LeftUp'
  ]);
});

test('a drag cannot start outside the picture and never presses at the outside start', () => {
  const h = harness();
  h.viewport.setRemoteSize(1000, 1000);
  h.viewport.setViewSize(1000, 500);
  h.engine.desktopDown({ id: 1, x: 100, y: 100 });
  h.engine.desktopMove({ id: 1, x: 500, y: 250 });
  h.engine.desktopMove({ id: 1, x: 600, y: 300 });
  h.engine.desktopUp({ id: 1, x: 600, y: 300 });
    assert.deepEqual(h.sink.log(), [], 'no press outside and no click after a swipe');
});

test('touchpad mode is the default and clicks at the centred pointer, not the touch point', () => {
  const sink = new RecordingSink();
  const viewport = new ViewportModel();
  viewport.setRemoteSize(2000, 1000);
  viewport.setViewSize(1000, 500);
  const engine = new InteractionEngine({ sink: sink, canSend: () => true, viewport: viewport });
  assert.equal(engine.getPointerMode(), 'relative');
  engine.desktopDown({ id: 1, x: 100, y: 100 });
  engine.desktopUp({ id: 1, x: 100, y: 100 });
  assert.deepEqual(sink.log(), ['Move(1000,500)', 'LeftDown', 'LeftUp']);
});

test('touchpad mode slides the pointer by the local delta at the current scale', () => {
  const h = harness();
  h.engine.setPointerMode('relative');
  h.engine.desktopDown({ id: 1, x: 500, y: 250 });
  h.engine.desktopMove({ id: 1, x: 520, y: 260 });
  assert.deepEqual(h.sink.log(), ['Move(1040,520)']);
  const cursor = h.engine.cursorPoint();
  assert.equal(cursor.known, true);
  assert.ok(Math.abs(cursor.x - 520) <= 1);
  assert.ok(Math.abs(cursor.y - 260) <= 1);
  h.engine.desktopUp({ id: 1, x: 520, y: 260 });
  assert.deepEqual(h.sink.log(), ['Move(1040,520)'], 'sliding does not click on release');
});

test('touchpad mode clamps the pointer to the remote display', () => {
  const h = harness();
  h.engine.setPointerMode('relative');
  h.engine.desktopDown({ id: 1, x: 500, y: 250 });
  h.engine.desktopMove({ id: 1, x: 0, y: 0 });
  assert.deepEqual(h.sink.log(), ['Move(0,0)']);
  h.engine.desktopMove({ id: 1, x: 3000, y: 3000 });
  assert.deepEqual(h.sink.log(), ['Move(0,0)', 'Move(1999,999)']);
});

test('touchpad mode sends nothing while the permission is revoked', () => {
  const h = harness();
  h.engine.setPointerMode('relative');
  h.setConnected(false);
  h.engine.desktopDown({ id: 1, x: 500, y: 250 });
  h.engine.desktopMove({ id: 1, x: 600, y: 300 });
  h.engine.desktopUp({ id: 1, x: 600, y: 300 });
  assert.deepEqual(h.sink.log(), []);
  assert.equal(h.engine.cursorPoint().known, false);
});

test('a held modifier is part of its own key event so the next click keeps it', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  const keyDown = h.sink.events[0];
  assert.equal(keyDown.type === 'keyDown' && keyDown.modifiers.ctrl, true);
  tap(h, 100, 100, 2);
  const pointerDown = h.sink.events[2];
  assert.equal(pointerDown.type === 'pointerDown' && pointerDown.modifiers.ctrl, true);
  h.engine.sideKeyUp('ctrl', 1, true);
  const keyUp = h.sink.events[h.sink.events.length - 1];
  assert.equal(keyUp.type === 'keyUp' && keyUp.modifiers.ctrl, false);
});

test('Ctrl and Shift together reach a click, matching the keyboard shortcut path', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  h.engine.sideKeyDown('shift', 2);
  tap(h, 300, 200, 3);
  let pointerDown = h.sink.events[0];
  for (let index = 0; index < h.sink.events.length; index++) {
    const item = h.sink.events[index];
    if (item.type === 'pointerDown') {
      pointerDown = item;
    }
  }
  assert.equal(pointerDown.type === 'pointerDown' && pointerDown.modifiers.ctrl, true);
  assert.equal(pointerDown.type === 'pointerDown' && pointerDown.modifiers.shift, true);
});

test('pointer mode right-click fires at the pointer without an extra tap', () => {
  const h = harness();
  h.engine.setPointerMode('relative');
  h.engine.desktopDown({ id: 1, x: 500, y: 250 });
  h.engine.desktopMove({ id: 1, x: 520, y: 260 });
  h.sink.clear();
  h.engine.tapRightAtCursor();
  assert.deepEqual(h.sink.log(), ['RightDown', 'RightUp']);
  const down = h.sink.events[0];
  assert.equal(down.type === 'pointerDown' && down.button === 'right' && down.x, 1040);
});

test('right-click at the pointer is ignored in absolute mode', () => {
  const h = harness();
  h.engine.tapRightAtCursor();
  assert.deepEqual(h.sink.log(), []);
});

test('holding still enters drag mode so even a tiny move drags', () => {
  const h = harness();
  h.engine.desktopDown({ id: 1, x: 100, y: 100 });
  assert.equal(h.engine.beginDrag(1), true);
  assert.deepEqual(h.sink.log(), ['Move(200,200)', 'LeftDown']);
  h.engine.desktopMove({ id: 1, x: 104, y: 100 });
  h.engine.desktopUp({ id: 1, x: 104, y: 100 });
  assert.deepEqual(h.sink.log(), [
    'Move(200,200)', 'LeftDown', 'Move(208,200)', 'LeftUp'
  ]);
});

test('a drag cannot be entered after the finger already swiped away', () => {
  const h = harness();
  h.engine.desktopDown({ id: 1, x: 100, y: 100 });
  h.engine.desktopMove({ id: 1, x: 300, y: 200 });
  h.sink.clear();
  assert.equal(h.engine.beginDrag(1), false);
  assert.deepEqual(h.sink.log(), []);
});

test('pointer mode can also hold to drag: the button stays down while the pointer moves', () => {
  const h = harness();
  h.engine.setPointerMode('relative');
  h.engine.desktopDown({ id: 1, x: 500, y: 250 });
  assert.equal(h.engine.beginDrag(1), true);
  h.engine.desktopMove({ id: 1, x: 520, y: 260 });
  h.engine.desktopUp({ id: 1, x: 520, y: 260 });
  assert.deepEqual(h.sink.log(), [
    'Move(1000,500)', 'LeftDown', 'Move(1040,520)', 'LeftUp'
  ]);
});

test('slider wheel steps reach the kernel and empty steps are ignored', () => {
  const h = harness();
  h.engine.wheel(0, 2);
  h.engine.wheel(0, 0);
  assert.deepEqual(h.sink.log(), ['Wheel(0,2)']);
});

test('show desktop sends Win+D in one gesture', () => {
  const h = harness();
  h.engine.showDesktop();
  assert.deepEqual(h.sink.log(), ['WinDown(command=true)', 'd(command=true)', 'WinUp']);
});

test('committed text travels as one text event', () => {
  const h = harness();
  h.engine.sendText('测试');
  h.engine.sendText('');
  assert.deepEqual(h.sink.log(), ['Text(测试)']);
});
