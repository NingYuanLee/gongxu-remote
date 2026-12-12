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
  const engine = new InteractionEngine({ sink: sink, canSend: () => connected, viewport: viewport });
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
  assert.deepEqual(h.sink.log(), ['ShiftDown', 'Enter(shift=true)', 'ShiftUp(shift=true)']);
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
    'CtrlDown',
    'Move(200,200)', 'LeftDown', 'LeftUp',
    'Move(600,400)', 'LeftDown', 'LeftUp',
    'CtrlUp(ctrl=true)',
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
  assert.deepEqual(h.sink.log(), ['ShiftDown', 'ShiftUp(shift=true)']);
  assert.equal(h.engine.hasActiveTouches(), false);
});

test('04 touch ids are independent of the order they are reported in', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 7);
  h.engine.desktopDown({ id: 3, x: 100, y: 100 });
  h.engine.sideKeyUp('ctrl', 7, true);
  h.engine.desktopUp({ id: 3, x: 100, y: 100 });
  assert.deepEqual(h.sink.log(), ['CtrlDown', 'CtrlUp(ctrl=true)', 'Move(200,200)', 'LeftDown', 'LeftUp']);
});

test('a touch owned by a side key is never accepted by the desktop path', () => {
  const h = harness();
  h.engine.sideKeyDown('shift', 5);
  h.engine.desktopDown({ id: 5, x: 100, y: 100 });
  h.engine.desktopMove({ id: 5, x: 400, y: 400 });
  h.engine.desktopUp({ id: 5, x: 400, y: 400 });
  h.engine.sideKeyUp('shift', 5, true);
  assert.deepEqual(h.sink.log(), ['ShiftDown', 'ShiftUp(shift=true)']);
});

test('duplicate down events for the same touch id are ignored', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  h.engine.sideKeyDown('ctrl', 1);
  h.engine.sideKeyDown('enter', 2);
  h.engine.sideKeyDown('enter', 2);
  h.engine.sideKeyUp('enter', 2, true);
  h.engine.sideKeyUp('ctrl', 1, true);
  assert.deepEqual(h.sink.log(), ['CtrlDown', 'Enter(ctrl=true)', 'CtrlUp(ctrl=true)']);
});

test('a second touch id on an already held key keeps one hold', () => {
  const h = harness();
  h.engine.sideKeyDown('shift', 1);
  h.engine.sideKeyDown('shift', 2);
  h.engine.sideKeyUp('shift', 1, true);
  assert.equal(h.engine.isKeyHeld('shift'), true);
  keyTap(h, 'enter', 3);
  h.engine.sideKeyUp('shift', 2, true);
  assert.deepEqual(h.sink.log(), ['ShiftDown', 'Enter(shift=true)', 'ShiftUp(shift=true)']);
});

test('05 one desktop finger plus one side-key finger is still a single-finger tap', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  tap(h, 500, 250, 2);
  h.engine.sideKeyUp('ctrl', 1, true);
  assert.equal(h.viewport.zoom, 1);
  assert.deepEqual(h.sink.log(), ['CtrlDown', 'Move(1000,500)', 'LeftDown', 'LeftUp', 'CtrlUp(ctrl=true)']);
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
});

test('committed text travels as one text event', () => {
  const h = harness();
  h.engine.sendText('测试');
  h.engine.sendText('');
  assert.deepEqual(h.sink.log(), ['Text(测试)']);
});
