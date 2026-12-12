import type { DesktopTouch } from '../engine/InputTypes';
import type { SideKeyId, SideKeySpec } from '../engine/SideKeys';
import { stageOneKeys } from '../engine/SideKeys';
import { AppController } from '../model/AppController';
import { SessionInfo } from '../model/Models';
import { SideKeyBar } from './SideKeyBar';

export class SurfaceController extends XComponentController {
  onCreated?: (surfaceId: string) => void;
  onChanged?: (surfaceId: string) => void;
  onDestroyed?: (surfaceId: string) => void;

  onSurfaceCreated(surfaceId: string): void {
    if (this.onCreated) {
      this.onCreated(surfaceId);
    }
  }

  onSurfaceChanged(surfaceId: string, rect: SurfaceRect): void {
    if (this.onChanged) {
      this.onChanged(surfaceId);
    }
  }

  onSurfaceDestroyed(surfaceId: string): void {
    if (this.onDestroyed) {
      this.onDestroyed(surfaceId);
    }
  }
}

/** Full-screen control page: remote picture, the two side-key columns and a small toolbar. */
@Component
export struct ControlView {
  @Prop session: SessionInfo = new SessionInfo();
  @Prop controlAllowed: boolean = true;
  @Prop saveOffer: boolean = false;
  @Prop banner: string = '';
  @Link imeOpen: boolean;
  @Prop @Watch('onHideImeSeq') hideImeSeq: number = 0;
  onDisconnect: () => void = (): void => {
  };
  onSaveDevice: () => void = (): void => {
  };
  @State sideKeysVisible: boolean = true;
  @State pressed: string[] = [];
  @State zoom: number = 1;
  @State panX: number = 0;
  @State panY: number = 0;
  @State toolbarExpanded: boolean = true;
  @State imeText: string = '';
  private controller: AppController = AppController.get();
  private surfaceController: SurfaceController = new SurfaceController();
  private leftKeys: SideKeySpec[] = [];
  private rightKeys: SideKeySpec[] = [];
  private surfaceId: string = '';
  private viewWidth: number = 0;
  private viewHeight: number = 0;

  aboutToAppear(): void {
    const stageKeys = stageOneKeys();
    this.leftKeys = stageKeys.filter((spec: SideKeySpec): boolean => spec.column === 'left');
    this.rightKeys = stageKeys.filter((spec: SideKeySpec): boolean => spec.column === 'right');
    this.surfaceController.onCreated = (surfaceId: string): void => {
      this.surfaceId = surfaceId;
      this.bindSurface();
    };
    this.surfaceController.onChanged = (surfaceId: string): void => {
      this.surfaceId = surfaceId;
      this.bindSurface();
    };
    this.surfaceController.onDestroyed = (surfaceId: string): void => {
      this.surfaceId = '';
      this.controller.unbindSurface();
    };
    this.controller.setViewportObserver((zoom: number, panX: number, panY: number): void => {
      this.zoom = zoom;
      this.panX = panX;
      this.panY = panY;
    });
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
  }

  aboutToDisappear(): void {
    this.controller.setViewportObserver(undefined);
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
    this.controller.engine.releaseAll('leave');
    if (this.surfaceId.length > 0) {
      this.controller.unbindSurface();
    }
  }

  onHideImeSeq(): void {
    if (this.imeOpen) {
      this.clearImeFocus();
    }
  }

  build() {
    Column() {
      this.toolbar()

      Row() {
        if (this.sideKeysVisible) {
          SideKeyBar({
            keys: this.leftKeys,
            pressed: this.pressed,
            onKeyTouch: (keyId: SideKeyId, phase: string, touchId: number, inside: boolean): void => {
              this.handleSideKeyTouch(keyId, phase, touchId, inside);
            }
          })
        }

        Stack() {
          XComponent({ id: 'remoteSurface', type: XComponentType.SURFACE, controller: this.surfaceController })
            .width('100%')
            .height('100%')
            .scale({ x: this.zoom, y: this.zoom, centerX: '50%', centerY: '50%' })
            .translate({ x: this.panX, y: this.panY })

          // Touch layer: takes every desktop touch and feeds it to the engine.
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#00000000')
            .focusable(false)
            .focusOnTouch(false)
            .hitTestBehavior(HitTestMode.Block)
            .onTouch((event: TouchEvent) => {
              this.handleDesktopTouch(event);
            })
        }
        .layoutWeight(1)
        .height('100%')
        .backgroundColor('#000000')
        .clip(true)
        .onAreaChange((oldValue: Area, newValue: Area) => {
          this.onViewResized(newValue.width as number, newValue.height as number);
        })

        if (this.sideKeysVisible) {
          SideKeyBar({
            keys: this.rightKeys,
            pressed: this.pressed,
            onKeyTouch: (keyId: SideKeyId, phase: string, touchId: number, inside: boolean): void => {
              this.handleSideKeyTouch(keyId, phase, touchId, inside);
            }
          })
        }
      }
      .layoutWeight(1)
      .width('100%')

      if (this.banner.length > 0) {
        Text(this.banner)
          .fontSize(12)
          .fontColor('#B3261E')
          .width('100%')
          .padding({ left: 12, right: 12, top: 4, bottom: 4 })
          .backgroundColor('#FDECEA')
      }

      // Capture target for the system keyboard. Committed text goes straight to the remote,
      // so the local box stays empty and nothing typed is stored on the phone.
      TextInput({ text: this.imeText })
        .id('remoteImeInput')
        .width(1)
        .height(1)
        .opacity(0)
        .onWillInsert((info: InsertValue): boolean => {
          if (info.previewText !== undefined && info.previewText.length > 0) {
            return true;
          }
          this.controller.sendText(info.insertText);
          return false;
        })
        .onWillDelete((info: DeleteValue): boolean => {
          this.controller.tapSideKey('backspace');
          return false;
        })
        .onSubmit(() => {
          this.controller.tapSideKey('enter');
        })
        .onChange((value: string) => {
          this.imeText = value;
        })
        .onFocus(() => {
          this.imeOpen = true;
        })
        .onBlur(() => {
          this.imeOpen = false;
        })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#101114')
  }

  @Builder
  toolbar() {
    Row({ space: 8 }) {
      Text(this.sessionLabel())
        .fontSize(13)
        .fontColor('#5F6368')
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.toolbarExpanded) {
        Text('输入法')
          .fontSize(13)
          .fontColor(this.imeOpen ? '#FFFFFF' : '#1F2329')
          .backgroundColor(this.imeOpen ? '#2A5BD7' : '#E4E6EA')
          .borderRadius(14)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .onClick(() => {
            this.toggleIme();
          })
        Text(this.sideKeysVisible ? '隐藏侧键' : '显示侧键')
          .fontSize(13)
          .fontColor('#1F2329')
          .backgroundColor('#E4E6EA')
          .borderRadius(14)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .onClick(() => {
            this.toggleSideKeys();
          })
        if (this.saveOffer) {
          Text('保存设备')
            .fontSize(13)
            .fontColor('#1F2329')
            .backgroundColor('#E4E6EA')
            .borderRadius(14)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .onClick(() => {
              this.onSaveDevice();
            })
        }
        Text('断开')
          .fontSize(13)
          .fontColor('#B3261E')
          .backgroundColor('#FDECEA')
          .borderRadius(14)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .onClick(() => {
            this.onDisconnect();
          })
      }
      Text(this.toolbarExpanded ? '收起' : '工具')
        .fontSize(13)
        .fontColor('#1F2329')
        .backgroundColor('#E4E6EA')
        .borderRadius(14)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .onClick(() => {
          this.toolbarExpanded = !this.toolbarExpanded;
        })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
    .backgroundColor('#FFFFFF')
  }

  private sessionLabel(): string {
    const name = this.session.hostname.length > 0 ? this.session.hostname : '远程桌面';
    let route = '连接方式未知';
    if (this.session.direct) {
      route = '直连';
    } else if (this.session.streamType.length > 0) {
      route = '中继';
    }
    const mode = this.controlAllowed ? '' : ' · 只读';
    return name + ' · ' + route + mode;
  }

  private bindSurface(): void {
    if (this.surfaceId.length === 0 || this.viewWidth <= 0 || this.viewHeight <= 0) {
      return;
    }
    this.controller.bindSurface(this.surfaceId, this.viewWidth, this.viewHeight);
  }

  private onViewResized(width: number, height: number): void {
    if (Math.abs(width - this.viewWidth) < 0.5 && Math.abs(height - this.viewHeight) < 0.5) {
      return;
    }
    this.viewWidth = width;
    this.viewHeight = height;
    this.controller.updateViewSize(width, height);
    this.bindSurface();
  }

  private handleDesktopTouch(event: TouchEvent): void {
    const engine = this.controller.engine;
    const changed = event.changedTouches;
    for (let index = 0; index < changed.length; index++) {
      const touch = changed[index];
      const sample: DesktopTouch = { id: touch.id, x: touch.x, y: touch.y };
      if (touch.type === TouchType.Down) {
        engine.desktopDown(sample);
      } else if (touch.type === TouchType.Move) {
        engine.desktopMove(sample);
      } else if (touch.type === TouchType.Up) {
        engine.desktopUp(sample);
      } else {
        engine.desktopCancel(sample);
      }
    }
  }

  private handleSideKeyTouch(keyId: SideKeyId, phase: string, touchId: number, inside: boolean): void {
    const engine = this.controller.engine;
    if (phase === 'down') {
      engine.sideKeyDown(keyId, touchId);
      this.markPressed(keyId, true);
    } else if (phase === 'move') {
      engine.sideKeyMove(keyId, touchId);
    } else if (phase === 'up') {
      engine.sideKeyUp(keyId, touchId, inside);
      this.markPressed(keyId, false);
    } else {
      engine.sideKeyCancel(keyId, touchId);
      this.markPressed(keyId, false);
    }
  }

  private markPressed(keyId: SideKeyId, down: boolean): void {
    if (down) {
      if (this.pressed.indexOf(keyId) < 0) {
        this.pressed = this.pressed.concat([keyId]);
      }
    } else if (this.pressed.indexOf(keyId) >= 0) {
      this.pressed = this.pressed.filter((id: string): boolean => id !== keyId);
    }
  }

  private toggleSideKeys(): void {
    if (this.sideKeysVisible) {
      this.controller.releaseForHiddenKeys();
      this.pressed = [];
      this.sideKeysVisible = false;
    } else {
      this.sideKeysVisible = true;
    }
  }

  private toggleIme(): void {
    if (this.imeOpen) {
      this.clearImeFocus();
      return;
    }
    try {
      this.getUIContext().getFocusController().requestFocus('remoteImeInput');
    } catch (error) {
      // the input cannot take focus right now; the button stays available for the next tap
    }
  }

  private clearImeFocus(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (error) {
      // nothing focused
    }
  }
}
