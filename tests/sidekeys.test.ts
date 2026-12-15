import test from 'node:test';
import assert from 'node:assert/strict';
import { InteractionEngine, describeEvent } from '../entry/src/main/ets/engine/InteractionEngine';
import type { InputSink, LogicalInputEvent } from '../entry/src/main/ets/engine/InputTypes';
import type { SideKeyId, SideKeySpec } from '../entry/src/main/ets/engine/SideKeys';
import { ALL_SIDE_KEYS, LEFT_COLUMN, RIGHT_COLUMN, STAGE_ONE_KEY_IDS, stageOneKeys } from '../entry/src/main/ets/engine/SideKeys';
import { ViewportModel } from '../entry/src/main/ets/engine/ViewportModel';

/**
 * The six keys that stay hidden until acceptance 01-05 pass (Esc, Tab, Alt, Backspace, Space, Win),
 * plus the fixed column order and the stage gate. Logic only: a recording sink replaces the kernel.
 */

class RecordingSink implements InputSink {
  events: LogicalInputEvent[] = [];
  send(event: LogicalInputEvent): void {
    this.events.push(event);
  }
  log(): string[] {
    return this.events.map(describeEvent);
  }
}

interface Harness {
  engine: InteractionEngine;
  sink: RecordingSink;
  viewport: ViewportModel;
}

/** View 1000x500 over remote 2000x1000: local (x,y) -> remote (2x,2y). */
function harness(): Harness {
  const sink = new RecordingSink();
  const viewport = new ViewportModel();
  viewport.setRemoteSize(2000, 1000);
  viewport.setViewSize(1000, 500);
  const engine = new InteractionEngine({
    sink: sink,
    canSend: () => true,
    viewport: viewport
  });
  engine.setPointerMode('absolute');
  return { engine: engine, sink: sink, viewport: viewport };
}

function tap(h: Harness, x: number, y: number, id: number): void {
  h.engine.desktopDown({ id: id, x: x, y: y });
  h.engine.desktopUp({ id: id, x: x, y: y });
}

function keyTap(h: Harness, key: SideKeyId, id: number, inside: boolean = true): void {
  h.engine.sideKeyDown(key, id);
  h.engine.sideKeyUp(key, id, inside);
}

function ids(specs: SideKeySpec[]): SideKeyId[] {
  return specs.map((spec: SideKeySpec): SideKeyId => spec.id);
}

function labels(specs: SideKeySpec[]): string[] {
  return specs.map((spec: SideKeySpec): string => spec.label);
}

test('layout: left column is Esc, Tab, Shift, Ctrl, Win, Alt in this order', () => {
  assert.deepEqual(ids(LEFT_COLUMN), ['esc', 'tab', 'shift', 'ctrl', 'win', 'alt']);
  assert.deepEqual(labels(LEFT_COLUMN), ['Esc', 'Tab', 'Shift', 'Ctrl', 'Win', 'Alt']);
  assert.ok(LEFT_COLUMN.every((spec: SideKeySpec): boolean => spec.column === 'left'));
});

test('layout: right column is PrtSc, Backspace, Enter, Show desktop, All windows, Keyboard', () => {
  assert.deepEqual(ids(RIGHT_COLUMN),
    ['printscreen', 'backspace', 'enter', 'showDesktop', 'showAllWindows', 'ime']);
  assert.deepEqual(labels(RIGHT_COLUMN), ['PrtSc', '⌫', 'Enter', '显示桌面', '所有窗口', '⌨']);
  assert.ok(RIGHT_COLUMN.every((spec: SideKeySpec): boolean => spec.column === 'right'));
});

test('layout: local keys carry no native key name', () => {
  for (const spec of ALL_SIDE_KEYS) {
    if (spec.kind === 'rightMode' || spec.kind === 'local') {
      assert.equal(spec.remoteName, '');
    } else {
      assert.ok(spec.remoteName.length > 0);
    }
  }
});

test('stage gate: all twelve side keys are wired', () => {
  assert.deepEqual(STAGE_ONE_KEY_IDS, [
    'esc', 'tab', 'shift', 'ctrl', 'win', 'alt',
    'printscreen', 'backspace', 'enter', 'showDesktop', 'showAllWindows', 'ime'
  ]);
  assert.deepEqual(ids(stageOneKeys()), STAGE_ONE_KEY_IDS);
});

test('tap keys fire exactly one press and no down or up', () => {
  const h = harness();
  keyTap(h, 'esc', 1);
  keyTap(h, 'tab', 2);
  keyTap(h, 'backspace', 3);
  keyTap(h, 'space', 4);
  assert.deepEqual(h.sink.log(), ['Esc', 'Tab', 'Backspace', 'Space']);
  assert.ok(h.sink.events.every((event: LogicalInputEvent): boolean => event.type === 'keyPress'));
});

test('tap keys carry the modifiers that are held', () => {
  const h = harness();
  h.engine.sideKeyDown('shift', 1);
  keyTap(h, 'tab', 2);
  keyTap(h, 'space', 3);
  h.engine.sideKeyUp('shift', 1, true);
  assert.deepEqual(h.sink.log(), ['ShiftDown(shift=true)', 'Tab(shift=true)', 'Space(shift=true)', 'ShiftUp']);
});

test('a tap key released outside its cap sends nothing', () => {
  const h = harness();
  h.engine.sideKeyDown('esc', 1);
  h.engine.sideKeyUp('esc', 1, false);
  assert.deepEqual(h.sink.log(), []);
});

test('Alt held, Tab tapped: one Alt+Tab, Alt stays until release', () => {
  const h = harness();
  h.engine.sideKeyDown('alt', 1);
  keyTap(h, 'tab', 2);
  h.engine.sideKeyUp('alt', 1, true);
  assert.deepEqual(h.sink.log(), ['AltDown(alt=true)', 'Tab(alt=true)', 'AltUp']);
});

test('Win alone is one down then one up; desktop taps while it is held carry command', () => {
  const h = harness();
  h.engine.sideKeyDown('win', 1);
  tap(h, 100, 100, 2);
  h.engine.sideKeyUp('win', 1, true);
  assert.deepEqual(h.sink.log(), ['WinDown(command=true)', 'Move(200,200)', 'LeftDown', 'LeftUp', 'WinUp']);
  const down = h.sink.events[2];
  assert.equal(down.type === 'pointerDown' && down.modifiers.command, true);
});

test('three modifiers held together reach the tap key and the pointer', () => {
  const h = harness();
  h.engine.sideKeyDown('shift', 1);
  h.engine.sideKeyDown('ctrl', 2);
  h.engine.sideKeyDown('alt', 3);
  keyTap(h, 'enter', 4);
  tap(h, 100, 100, 5);
  h.engine.sideKeyUp('alt', 3, true);
  h.engine.sideKeyUp('ctrl', 2, true);
  h.engine.sideKeyUp('shift', 1, true);
  assert.deepEqual(h.sink.log(), [
    'ShiftDown(shift=true)',
    'CtrlDown(ctrl=true,shift=true)',
    'AltDown(alt=true,ctrl=true,shift=true)',
    'Enter(alt=true,ctrl=true,shift=true)',
    'Move(200,200)',
    'LeftDown',
    'LeftUp',
    'AltUp(ctrl=true,shift=true)',
    'CtrlUp(shift=true)',
    'ShiftUp'
  ]);
});

test('two fingers on the same modifier key send one down and one up', () => {
  const h = harness();
  h.engine.sideKeyDown('ctrl', 1);
  h.engine.sideKeyDown('ctrl', 2);
  h.engine.sideKeyUp('ctrl', 1, true);
  assert.deepEqual(h.sink.log(), ['CtrlDown(ctrl=true)']);
  h.engine.sideKeyUp('ctrl', 2, true);
  assert.deepEqual(h.sink.log(), ['CtrlDown(ctrl=true)', 'CtrlUp']);
});

test('a cancelled modifier key is released', () => {
  const h = harness();
  h.engine.sideKeyDown('alt', 1);
  h.engine.sideKeyCancel('alt', 1);
  assert.deepEqual(h.sink.log(), ['AltDown(alt=true)', 'AltUp']);
  assert.equal(h.engine.isKeyHeld('alt'), false);
});

test('soft keyboard backspace and enter each send one press through touch id -1', () => {
  const h = harness();
  h.engine.sideKeyDown('backspace', -1);
  h.engine.sideKeyUp('backspace', -1, true);
  h.engine.sideKeyDown('enter', -1);
  h.engine.sideKeyUp('enter', -1, true);
  assert.deepEqual(h.sink.log(), ['Backspace', 'Enter']);
});

test('the six remaining keys never switch the desktop button to right', () => {
  const h = harness();
  h.engine.sideKeyDown('space', 1);
  tap(h, 100, 100, 2);
  h.engine.sideKeyUp('space', 1, true);
  keyTap(h, 'esc', 3);
  tap(h, 300, 200, 4);
  assert.deepEqual(h.sink.log(), [
    'Move(200,200)', 'LeftDown', 'LeftUp', 'Space',
    'Esc',
    'Move(600,400)', 'LeftDown', 'LeftUp'
  ]);
  assert.equal(h.engine.isRightModeActive(), false);
  assert.equal(h.viewport.zoom, 1);
});
