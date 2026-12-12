/**
 * Touch routing and side-key semantics for the control page.
 *
 * Rules enforced here (see the handover document, section 4):
 *  - every finger is owned by exactly one source, tracked by touch id;
 *  - a side-key touch never reaches the desktop path, and never counts toward pinch zoom;
 *  - real modifiers (Shift/Ctrl/Alt/Win) are remote key state; the right-click key only
 *    switches a local mode, and the button is latched when the desktop touch goes down;
 *  - cancel, blur, hide, background, rotation, leaving and disconnect all release state.
 *
 * The engine only emits logical events; translating them to native payloads is the adapter's job.
 */
import type {
  DesktopTouch,
  InputSink,
  LogicalInputEvent,
  Modifiers,
  MouseButton
} from './InputTypes';
import { sideKeySpec } from './SideKeys';
import type { SideKeyId } from './SideKeys';
import { ViewportModel } from './ViewportModel';

export type ReleaseReason =
  | 'cancel'
  | 'blur'
  | 'hidden'
  | 'background'
  | 'rotate'
  | 'leave'
  | 'disconnect'
  | 'reset';

export interface EngineConfig {
  sink: InputSink;
  /** True only while an authenticated, control-allowed session is active. */
  canSend: () => boolean;
  viewport: ViewportModel;
  onViewportChange?: () => void;
  tapSlopPx?: number;
  pinchThresholdPx?: number;
  twoFingerSlopPx?: number;
  wheelStepPx?: number;
}

interface DesktopTouchState {
  id: number;
  startX: number;
  startY: number;
  lastX: number;
  lastY: number;
  button: MouseButton;
  dragging: boolean;
  residue: boolean;
}

type TwoFingerMode = 'undecided' | 'zoom' | 'pan' | 'scroll';

interface TwoFingerState {
  idA: number;
  idB: number;
  startDist: number;
  startCx: number;
  startCy: number;
  lastDist: number;
  lastCx: number;
  lastCy: number;
  mode: TwoFingerMode;
}

const MODIFIER_ORDER: SideKeyId[] = ['shift', 'ctrl', 'alt', 'win'];

export class InteractionEngine {
  private readonly sink: InputSink;
  private readonly canSend: () => boolean;
  readonly viewport: ViewportModel;
  private readonly onViewportChange?: () => void;
  private readonly tapSlopPx: number;
  private readonly pinchThresholdPx: number;
  private readonly twoFingerSlopPx: number;
  private readonly wheelStepPx: number;

  private readonly sideHolders: Map<number, SideKeyId> = new Map<number, SideKeyId>();
  private readonly modifierHolders: Map<SideKeyId, Set<number>> = new Map<SideKeyId, Set<number>>();
  private readonly rightModeHolders: Set<number> = new Set<number>();
  private readonly desktopTouches: Map<number, DesktopTouchState> = new Map<number, DesktopTouchState>();
  private twoFinger?: TwoFingerState;
  private wheelAccumX: number = 0;
  private wheelAccumY: number = 0;
  private lastPointerX: number = -1;
  private lastPointerY: number = -1;
  lastReleaseReason: string = '';

  constructor(config: EngineConfig) {
    this.sink = config.sink;
    this.canSend = config.canSend;
    this.viewport = config.viewport;
    this.tapSlopPx = config.tapSlopPx ?? 10;
    this.pinchThresholdPx = config.pinchThresholdPx ?? 12;
    this.twoFingerSlopPx = config.twoFingerSlopPx ?? 14;
    this.wheelStepPx = config.wheelStepPx ?? 24;
    if (config.onViewportChange) {
      this.onViewportChange = config.onViewportChange;
    }
  }

  // ---- side keys -------------------------------------------------------------------

  sideKeyDown(keyId: SideKeyId, touchId: number): void {
    if (this.sideHolders.has(touchId)) {
      return;
    }
    this.sideHolders.set(touchId, keyId);
    const spec = sideKeySpec(keyId);
    if (spec.kind === 'modifier') {
      const modifiers = this.modifiers();
      const wasHeld = this.isKeyHeld(keyId);
      this.addModifierHolder(keyId, touchId);
      if (!wasHeld) {
        this.emitKey('keyDown', spec.remoteName, modifiers);
      }
    } else if (spec.kind === 'rightMode') {
      this.rightModeHolders.add(touchId);
    }
  }

  /** Moves never change ownership: a finger that started on a key stays with that key. */
  sideKeyMove(keyId: SideKeyId, touchId: number): void {
    if (this.sideHolders.get(touchId) !== keyId) {
      return;
    }
  }

  sideKeyUp(keyId: SideKeyId, touchId: number, insideKey: boolean): void {
    if (this.sideHolders.get(touchId) !== keyId) {
      return;
    }
    const modifiers = this.modifiers();
    this.sideHolders.delete(touchId);
    const spec = sideKeySpec(keyId);
    if (spec.kind === 'modifier') {
      const wasHeld = this.isKeyHeld(keyId);
      this.removeModifierHolder(keyId, touchId);
      if (wasHeld && !this.isKeyHeld(keyId)) {
        this.emitKey('keyUp', spec.remoteName, modifiers);
      }
    } else if (spec.kind === 'rightMode') {
      this.rightModeHolders.delete(touchId);
    } else if (insideKey) {
      this.emitKey('keyPress', spec.remoteName, modifiers);
    }
  }

  sideKeyCancel(keyId: SideKeyId, touchId: number): void {
    if (this.sideHolders.get(touchId) !== keyId) {
      return;
    }
    const modifiers = this.modifiers();
    this.sideHolders.delete(touchId);
    const spec = sideKeySpec(keyId);
    if (spec.kind === 'modifier') {
      const wasHeld = this.isKeyHeld(keyId);
      this.removeModifierHolder(keyId, touchId);
      if (wasHeld && !this.isKeyHeld(keyId)) {
        this.emitKey('keyUp', spec.remoteName, modifiers);
      }
    } else if (spec.kind === 'rightMode') {
      this.rightModeHolders.delete(touchId);
    }
  }

  isKeyHeld(keyId: SideKeyId): boolean {
    const holders = this.modifierHolders.get(keyId);
    return holders !== undefined && holders.size > 0;
  }

  isRightModeActive(): boolean {
    return this.rightModeHolders.size > 0;
  }

  // ---- desktop ---------------------------------------------------------------------

  desktopDown(touch: DesktopTouch): void {
    if (this.sideHolders.has(touch.id) || this.desktopTouches.has(touch.id)) {
      return;
    }
    const state: DesktopTouchState = {
      id: touch.id,
      startX: touch.x,
      startY: touch.y,
      lastX: touch.x,
      lastY: touch.y,
      button: this.isRightModeActive() ? 'right' : 'left',
      dragging: false,
      residue: false
    };
    this.desktopTouches.set(touch.id, state);
    if (this.twoFinger) {
      state.residue = true;
      return;
    }
    if (this.desktopTouches.size >= 2) {
      this.beginTwoFinger();
    }
  }

  desktopMove(touch: DesktopTouch): void {
    const state = this.desktopTouches.get(touch.id);
    if (!state) {
      return;
    }
    state.lastX = touch.x;
    state.lastY = touch.y;
    if (this.twoFinger) {
      if (this.twoFinger.idA === touch.id || this.twoFinger.idB === touch.id) {
        this.updateTwoFinger();
      }
      return;
    }
    if (state.residue) {
      return;
    }
    if (!state.dragging) {
      const moved = Math.hypot(touch.x - state.startX, touch.y - state.startY);
      if (moved < this.tapSlopPx) {
        return;
      }
      if (!this.emitPointer('pointerDown', state.button, state.startX, state.startY)) {
        return;
      }
      state.dragging = true;
    }
    this.emitPointerMove(touch.x, touch.y);
  }

  desktopUp(touch: DesktopTouch): void {
    const state = this.desktopTouches.get(touch.id);
    if (!state) {
      return;
    }
    this.desktopTouches.delete(touch.id);
    if (this.twoFinger && (this.twoFinger.idA === touch.id || this.twoFinger.idB === touch.id)) {
      this.endTwoFinger();
      return;
    }
    if (state.residue) {
      return;
    }
    if (state.dragging) {
      this.emitPointer('pointerUp', state.button, touch.x, touch.y);
    } else {
      this.emitTap(state.button, touch.x, touch.y);
    }
  }

  desktopCancel(touch: DesktopTouch): void {
    const state = this.desktopTouches.get(touch.id);
    if (!state) {
      return;
    }
    this.desktopTouches.delete(touch.id);
    if (this.twoFinger && (this.twoFinger.idA === touch.id || this.twoFinger.idB === touch.id)) {
      this.endTwoFinger();
    }
    if (state.dragging) {
      this.emitPointer('pointerUp', state.button, state.lastX, state.lastY);
    }
  }

  /** Text committed by the soft keyboard. Never held as key state, so nothing to release. */
  sendText(text: string): void {
    if (text.length === 0 || !this.canSend()) {
      return;
    }
    this.sink.send({ type: 'text', text: text });
  }

  // ---- lifecycle -------------------------------------------------------------------

  /**
   * Drops every touch, pending tap and held key. While the session is still usable the
   * matching releases are sent first; after a disconnect only local state is cleared so
   * nothing can be replayed into a later session.
   */
  releaseAll(reason: ReleaseReason): void {
    this.lastReleaseReason = reason;
    if (this.canSend()) {
      const modifiers = this.modifiers();
      this.desktopTouches.forEach((state: DesktopTouchState) => {
        if (state.dragging) {
          const point = this.viewport.localToRemote(state.lastX, state.lastY);
          this.sink.send({
            type: 'pointerUp',
            button: state.button,
            x: point.x,
            y: point.y,
            modifiers: modifiers
          });
        }
      });
      for (const keyId of MODIFIER_ORDER) {
        if (this.isKeyHeld(keyId)) {
          this.sink.send({ type: 'keyUp', name: sideKeySpec(keyId).remoteName, modifiers: modifiers });
        }
      }
    }
    this.sideHolders.clear();
    this.modifierHolders.clear();
    this.rightModeHolders.clear();
    this.desktopTouches.clear();
    this.twoFinger = undefined;
    this.wheelAccumX = 0;
    this.wheelAccumY = 0;
    this.lastPointerX = -1;
    this.lastPointerY = -1;
  }

  hasActiveTouches(): boolean {
    return this.sideHolders.size > 0 || this.desktopTouches.size > 0;
  }

  modifiers(): Modifiers {
    return {
      alt: this.isKeyHeld('alt'),
      ctrl: this.isKeyHeld('ctrl'),
      shift: this.isKeyHeld('shift'),
      command: this.isKeyHeld('win')
    };
  }

  // ---- internals -------------------------------------------------------------------

  private addModifierHolder(keyId: SideKeyId, touchId: number): void {
    const holders = this.modifierHolders.get(keyId);
    if (holders) {
      holders.add(touchId);
      return;
    }
    const created = new Set<number>();
    created.add(touchId);
    this.modifierHolders.set(keyId, created);
  }

  private removeModifierHolder(keyId: SideKeyId, touchId: number): void {
    const holders = this.modifierHolders.get(keyId);
    if (!holders) {
      return;
    }
    holders.delete(touchId);
    if (holders.size === 0) {
      this.modifierHolders.delete(keyId);
    }
  }

  private beginTwoFinger(): void {
    const ids = Array.from(this.desktopTouches.keys());
    if (ids.length < 2) {
      return;
    }
    const first = this.desktopTouches.get(ids[0]);
    const second = this.desktopTouches.get(ids[1]);
    if (!first || !second) {
      return;
    }
    const pair = [first, second];
    for (const state of pair) {
      if (state.dragging) {
        this.emitPointer('pointerUp', state.button, state.lastX, state.lastY);
        state.dragging = false;
      }
      state.residue = true;
    }
    const startDist = Math.hypot(first.lastX - second.lastX, first.lastY - second.lastY);
    const startCx = (first.lastX + second.lastX) / 2;
    const startCy = (first.lastY + second.lastY) / 2;
    this.twoFinger = {
      idA: first.id,
      idB: second.id,
      startDist: startDist,
      startCx: startCx,
      startCy: startCy,
      lastDist: startDist,
      lastCx: startCx,
      lastCy: startCy,
      mode: 'undecided'
    };
  }

  private updateTwoFinger(): void {
    const gesture = this.twoFinger;
    if (!gesture) {
      return;
    }
    const first = this.desktopTouches.get(gesture.idA);
    const second = this.desktopTouches.get(gesture.idB);
    if (!first || !second) {
      this.endTwoFinger();
      return;
    }
    const dist = Math.hypot(first.lastX - second.lastX, first.lastY - second.lastY);
    const cx = (first.lastX + second.lastX) / 2;
    const cy = (first.lastY + second.lastY) / 2;
    const dDist = dist - gesture.lastDist;
    const dCx = cx - gesture.lastCx;
    const dCy = cy - gesture.lastCy;
    if (gesture.mode === 'undecided') {
      if (Math.abs(dist - gesture.startDist) >= this.pinchThresholdPx) {
        gesture.mode = 'zoom';
      } else if (Math.hypot(cx - gesture.startCx, cy - gesture.startCy) >= this.twoFingerSlopPx) {
        gesture.mode = this.viewport.isZoomed ? 'pan' : 'scroll';
      }
    }
    if (gesture.mode === 'zoom') {
      if (gesture.lastDist > 0 && dist > 0) {
        this.viewport.zoomAbout(dist / gesture.lastDist, cx, cy);
      }
      this.viewport.panBy(dCx, dCy);
      this.notifyViewport();
    } else if (gesture.mode === 'pan') {
      this.viewport.panBy(dCx, dCy);
      this.notifyViewport();
    } else if (gesture.mode === 'scroll') {
      this.accumulateWheel(-dCx, -dCy);
    }
    gesture.lastDist = dist;
    gesture.lastCx = cx;
    gesture.lastCy = cy;
  }

  private endTwoFinger(): void {
    this.twoFinger = undefined;
    this.wheelAccumX = 0;
    this.wheelAccumY = 0;
  }

  private accumulateWheel(dx: number, dy: number): void {
    this.wheelAccumX += dx;
    this.wheelAccumY += dy;
    const stepX = Math.trunc(this.wheelAccumX / this.wheelStepPx);
    const stepY = Math.trunc(this.wheelAccumY / this.wheelStepPx);
    if (stepX === 0 && stepY === 0) {
      return;
    }
    this.wheelAccumX -= stepX * this.wheelStepPx;
    this.wheelAccumY -= stepY * this.wheelStepPx;
    if (!this.canSend()) {
      return;
    }
    this.sink.send({ type: 'wheel', dx: stepX, dy: stepY, modifiers: this.modifiers() });
  }

  private notifyViewport(): void {
    if (this.onViewportChange) {
      this.onViewportChange();
    }
  }

  private emitKey(type: 'keyDown' | 'keyUp' | 'keyPress', name: string, modifiers: Modifiers): void {
    if (!this.canSend()) {
      return;
    }
    this.sink.send({ type: type, name: name, modifiers: modifiers });
  }

  private emitTap(button: MouseButton, localX: number, localY: number): void {
    if (!this.canSend()) {
      return;
    }
    const point = this.viewport.localToRemote(localX, localY);
    if (!point.inside) {
      return;
    }
    const modifiers = this.modifiers();
    this.sendPointerMove(point.x, point.y, modifiers);
    this.sink.send({ type: 'pointerDown', button: button, x: point.x, y: point.y, modifiers: modifiers });
    this.sink.send({ type: 'pointerUp', button: button, x: point.x, y: point.y, modifiers: modifiers });
  }

  private emitPointer(kind: 'pointerDown' | 'pointerUp', button: MouseButton, localX: number, localY: number): boolean {
    if (!this.canSend()) {
      return false;
    }
    const point = this.viewport.localToRemote(localX, localY);
    if (kind === 'pointerDown' && !point.inside) {
      return false;
    }
    const modifiers = this.modifiers();
    this.sendPointerMove(point.x, point.y, modifiers);
    this.sink.send({ type: kind, button: button, x: point.x, y: point.y, modifiers: modifiers });
    return true;
  }

  private emitPointerMove(localX: number, localY: number): void {
    if (!this.canSend()) {
      return;
    }
    const point = this.viewport.localToRemote(localX, localY);
    this.sendPointerMove(point.x, point.y, this.modifiers());
  }

  /** A move is only sent when the remote pointer actually changes position. */
  private sendPointerMove(x: number, y: number, modifiers: Modifiers): void {
    if (x === this.lastPointerX && y === this.lastPointerY) {
      return;
    }
    this.lastPointerX = x;
    this.lastPointerY = y;
    this.sink.send({ type: 'pointerMove', x: x, y: y, modifiers: modifiers });
  }
}

export function describeEvent(event: LogicalInputEvent): string {
  const keyName = (name: string): string => {
    if (name === 'VK_SHIFT') {
      return 'Shift';
    }
    if (name === 'VK_CONTROL') {
      return 'Ctrl';
    }
    if (name === 'VK_MENU') {
      return 'Alt';
    }
    if (name === 'Meta') {
      return 'Win';
    }
    if (name === 'VK_RETURN') {
      return 'Enter';
    }
    if (name === 'VK_BACK') {
      return 'Backspace';
    }
    if (name === 'VK_SPACE') {
      return 'Space';
    }
    if (name === 'VK_ESCAPE') {
      return 'Esc';
    }
    if (name === 'VK_TAB') {
      return 'Tab';
    }
    return name;
  };
  const flag = (label: string, on: boolean): string => (on ? label + '=true' : '');
  const mods = (m: Modifiers): string => {
    const parts = [flag('alt', m.alt), flag('ctrl', m.ctrl), flag('shift', m.shift), flag('command', m.command)]
      .filter((part: string) => part.length > 0);
    return parts.length > 0 ? '(' + parts.join(',') + ')' : '';
  };
  switch (event.type) {
    case 'keyDown':
      return keyName(event.name) + 'Down' + mods(event.modifiers);
    case 'keyUp':
      return keyName(event.name) + 'Up' + mods(event.modifiers);
    case 'keyPress':
      return keyName(event.name) + mods(event.modifiers);
    case 'pointerMove':
      return 'Move(' + event.x + ',' + event.y + ')';
    case 'pointerDown':
      return (event.button === 'right' ? 'RightDown' : 'LeftDown');
    case 'pointerUp':
      return (event.button === 'right' ? 'RightUp' : 'LeftUp');
    case 'wheel':
      return 'Wheel(' + event.dx + ',' + event.dy + ')';
    case 'text':
      return 'Text(' + event.text + ')';
  }
}
