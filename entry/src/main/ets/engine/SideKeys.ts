/** Fixed two-column side key layout. Order is part of the product spec and must not be swapped. */

export type SideKeyId =
  | 'esc'
  | 'tab'
  | 'shift'
  | 'ctrl'
  | 'alt'
  | 'backspace'
  | 'enter'
  | 'space'
  | 'rightClick'
  | 'win'
  | 'printscreen'
  | 'ime'
  | 'showDesktop'
  | 'showAllWindows';

export type SideKeyKind = 'tap' | 'modifier' | 'rightMode' | 'local';
export type SideKeyColumn = 'left' | 'right';

export interface SideKeySpec {
  id: SideKeyId;
  label: string;
  kind: SideKeyKind;
  /** Native key name. Empty for the local right-click mode key. */
  remoteName: string;
  column: SideKeyColumn;
}

export const LEFT_COLUMN: SideKeySpec[] = [
  { id: 'esc', label: 'Esc', kind: 'tap', remoteName: 'VK_ESCAPE', column: 'left' },
  { id: 'tab', label: 'Tab', kind: 'tap', remoteName: 'VK_TAB', column: 'left' },
  { id: 'shift', label: 'Shift', kind: 'modifier', remoteName: 'VK_SHIFT', column: 'left' },
  { id: 'ctrl', label: 'Ctrl', kind: 'modifier', remoteName: 'VK_CONTROL', column: 'left' },
  { id: 'win', label: 'Win', kind: 'modifier', remoteName: 'Meta', column: 'left' },
  { id: 'alt', label: 'Alt', kind: 'modifier', remoteName: 'VK_MENU', column: 'left' }
];

export const RIGHT_COLUMN: SideKeySpec[] = [
  { id: 'printscreen', label: 'PrtSc', kind: 'tap', remoteName: 'VK_SNAPSHOT', column: 'right' },
  { id: 'backspace', label: '⌫', kind: 'tap', remoteName: 'VK_BACK', column: 'right' },
  { id: 'enter', label: 'Enter', kind: 'tap', remoteName: 'VK_RETURN', column: 'right' },
  { id: 'showDesktop', label: '显示桌面', kind: 'local', remoteName: '', column: 'right' },
  { id: 'showAllWindows', label: '所有窗口', kind: 'local', remoteName: '', column: 'right' },
  { id: 'ime', label: '⌨', kind: 'local', remoteName: '', column: 'right' }
];

/** Keys used by the drawer/scroll-slider buttons or by tests; no column renders them. */
const EXTRA_KEYS: SideKeySpec[] = [
  { id: 'space', label: 'Space', kind: 'tap', remoteName: 'VK_SPACE', column: 'left' },
  { id: 'rightClick', label: '右键', kind: 'rightMode', remoteName: '', column: 'right' }
];

export const ALL_SIDE_KEYS: SideKeySpec[] = LEFT_COLUMN.concat(RIGHT_COLUMN).concat(EXTRA_KEYS);

/** Stage C: only these four keys are wired in the control page until acceptance 01-05 pass. */
export const STAGE_ONE_KEY_IDS: SideKeyId[] = [
  'esc', 'tab', 'shift', 'ctrl', 'win', 'alt',
  'printscreen', 'backspace', 'enter', 'showDesktop', 'showAllWindows', 'ime'
];

export function sideKeySpec(id: SideKeyId): SideKeySpec {
  for (const spec of ALL_SIDE_KEYS) {
    if (spec.id === id) {
      return spec;
    }
  }
  throw new Error('unknown side key: ' + id);
}

export function stageOneKeys(): SideKeySpec[] {
  const result: SideKeySpec[] = [];
  for (const spec of ALL_SIDE_KEYS) {
    if (STAGE_ONE_KEY_IDS.indexOf(spec.id) >= 0) {
      result.push(spec);
    }
  }
  return result;
}
