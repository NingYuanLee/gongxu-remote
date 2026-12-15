/** Logical input events shared by the interaction engine, the adapter and the tests. */

export type MouseButton = 'left' | 'right';

/** absolute: a touch lands where it is. relative: a slide moves the remote pointer like a touchpad. */
export type PointerMode = 'absolute' | 'relative';

export interface Modifiers {
  alt: boolean;
  ctrl: boolean;
  shift: boolean;
  command: boolean;
}

export interface KeyDownEvent {
  type: 'keyDown';
  name: string;
  modifiers: Modifiers;
}

export interface KeyUpEvent {
  type: 'keyUp';
  name: string;
  modifiers: Modifiers;
}

export interface KeyPressEvent {
  type: 'keyPress';
  name: string;
  modifiers: Modifiers;
}

export interface PointerMoveEvent {
  type: 'pointerMove';
  x: number;
  y: number;
  modifiers: Modifiers;
}

export interface PointerDownEvent {
  type: 'pointerDown';
  button: MouseButton;
  x: number;
  y: number;
  modifiers: Modifiers;
}

export interface PointerUpEvent {
  type: 'pointerUp';
  button: MouseButton;
  x: number;
  y: number;
  modifiers: Modifiers;
}

export interface WheelEvent {
  type: 'wheel';
  dx: number;
  dy: number;
  modifiers: Modifiers;
}

export interface TextEvent {
  type: 'text';
  text: string;
}

/** One physical action travels exactly one path: every send goes through this union. */
export type LogicalInputEvent =
  | KeyDownEvent
  | KeyUpEvent
  | KeyPressEvent
  | PointerMoveEvent
  | PointerDownEvent
  | PointerUpEvent
  | WheelEvent
  | TextEvent;

export interface InputSink {
  send(event: LogicalInputEvent): void;
}

export interface DesktopTouch {
  id: number;
  x: number;
  y: number;
}

export function noModifiers(): Modifiers {
  return { alt: false, ctrl: false, shift: false, command: false };
}
