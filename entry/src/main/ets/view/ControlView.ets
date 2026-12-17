import type { DesktopTouch } from '../engine/InputTypes';
import type { SideKeyId, SideKeySpec } from '../engine/SideKeys';
import { stageOneKeys } from '../engine/SideKeys';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FrameCallback, KeyboardAvoidMode } from '@kit.ArkUI';
import { AppController } from '../model/AppController';
import { Haptics } from '../model/Haptics';
import { SessionInfo } from '../model/Models';
import { SideKeyBar } from './SideKeyBar';

const IME_SENTINEL: string = '11111111111111111111111111111111';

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

class VideoFrameCallback extends FrameCallback {
  private tick: () => void;

  constructor(tick: () => void) {
    super();
    this.tick = tick;
  }

  onFrame(frameTimeInNano: number): void {
    this.tick();
  }
}

/** Full-screen control page: remote picture, the two side-key columns and a small toolbar. */
@Component
export struct ControlView {
  @Prop @Watch('onSessionChanged') session: SessionInfo = new SessionInfo();
  @Prop controlAllowed: boolean = true;
  @Prop saveOffer: boolean = false;
  @Prop banner: string = '';
  @Link imeOpen: boolean;
  @Prop @Watch('onHideImeSeq') hideImeSeq: number = 0;
  @Prop @Watch('onCursorSeq') cursorSeq: number = 0;
  onDisconnect: () => void = (): void => {
  };
  onReconnect: () => void = (): void => {
  };
  onSaveDevice: () => void = (): void => {
  };
  @State pressed: string[] = [];
  @State zoom: number = 1;
  @State panX: number = 0;
  @State panY: number = 0;
  @State imeText: string = IME_SENTINEL;
  @State cursorX: number = 0;
  @State cursorY: number = 0;
  @State cursorVisible: boolean = false;
  @State pointerRelative: boolean = true;
  @State dragging: boolean = false;
  @State menuVisible: boolean = false;
  @State menuPressed: boolean = false;
  @State rightIconPressed: boolean = false;
  @State imeIconPressed: boolean = false;
  @State autoImeOnDoubleTap: boolean = true;
  @State privacyOn: boolean = true;
  @State privacyHint: string = '';
  @State lockOnDisconnect: boolean = true;
  @State imeDebug: string = '';
  @State cursorW: number = 0;
  @State cursorH: number = 0;
  @State cursorInkW: number = 0;
  @State cursorInkH: number = 0;
  @State cursorInkPixels: number = 0;
  @State cursorIsText: boolean = false;
  @State scrollWheelSpin: number = 0;
  private scrollWheelStartY: number = 0;
  private scrollWheelSteps: number = 0;
  private scrollWheelTouchId: number = -1;
  @State signalLevel: number = 0;
  private signalTimer: number = -1;
  private videoCallback: VideoFrameCallback | undefined = undefined;
  private frameCount: number = 0;
  private sampleStart: number = 0;
  private frameBusy: boolean = false;
  private frameGeneration: number = 0;
  @State videoFrame: image.PixelMap | undefined = undefined;

  @State cursorBitmap: image.PixelMap | undefined = undefined;
  @State cursorDrawWidth: number = 0;
  @State cursorDrawHeight: number = 0;
  @State cursorOffsetX: number = 0;
  @State cursorOffsetY: number = 0;
  private controller: AppController = AppController.get();
  private surfaceController: SurfaceController = new SurfaceController();
  private leftKeys: SideKeySpec[] = [];
  private rightKeys: SideKeySpec[] = [];
  private surfaceId: string = '';
  private imeController: TextInputController = new TextInputController();
  private lastImeEcho: string = '';
  private lastImeEchoAt: number = 0;
  private lastTapAt: number = -1000;
  private lastTapX: number = 0;
  private lastTapY: number = 0;
  private viewWidth: number = 0;
  private viewHeight: number = 0;
  private dragTimers: Map<number, number> = new Map<number, number>();

  aboutToAppear(): void {
    const stageKeys = stageOneKeys();
    this.leftKeys = stageKeys.filter((spec: SideKeySpec): boolean => spec.column === 'left');
    this.rightKeys = stageKeys.filter((spec: SideKeySpec): boolean => spec.column === 'right');
    this.pointerRelative = this.controller.engine.getPointerMode() === 'relative';
    this.privacyOn = this.controller.privacyMode;
    this.lockOnDisconnect = this.controller.lockOnDisconnect;
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
    } catch (error) {
    }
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
    this.sampleSignalState();
    const context = this.getUIContext();
    const callback = new VideoFrameCallback((): void => {
      if (this.videoCallback !== callback) {
        return;
      }
      context.postFrameCallback(callback);
      this.readVideoFrame();
    });
    this.videoCallback = callback;
    context.postFrameCallback(callback);
    this.signalTimer = setInterval((): void => {
      this.sampleSignalState();
    }, 1500);
  }

  private clearVideoFrame(): void {
    this.frameGeneration++;
    this.frameCount = 0;
    this.sampleStart = 0;
    const old = this.videoFrame;
    this.videoFrame = undefined;
    old?.release();
  }

  private async readVideoFrame(): Promise<void> {
    if (this.frameBusy || this.controller.phase !== 'connected') {
      return;
    }
    const info = this.controller.session;
    const width = info.remoteWidth;
    const height = info.remoteHeight;
    const bytes = this.controller.adapter.takeVideoFrame(info.display, width * height * 4);
    if (!bytes) {
      return;
    }
    const generation = this.frameGeneration;
    const sessionId = this.controller.adapter.sessionId;
    this.frameBusy = true;
    try {
      const frame = await image.createPixelMap(bytes.buffer, {
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.OPAQUE,
        size: { width: width, height: height }
      });
      if (generation !== this.frameGeneration || sessionId !== this.controller.adapter.sessionId) {
        frame.release();
        return;
      }
      const old = this.videoFrame;
      this.videoFrame = frame;
      const now = Date.now();
      if (this.sampleStart === 0) {
        this.sampleStart = now;
      } else {
        this.frameCount++;
        const elapsed = now - this.sampleStart;
        if (elapsed >= 5000) {
          hilog.info(0x0001, 'LingqiRemote', 'RGBA updates/s=%{public}d', Math.round(this.frameCount * 1000 / elapsed));
          this.frameCount = 0;
          this.sampleStart = now;
        }
      }
      old?.release();
    } catch (error) {
      // A later frame can recover without interrupting input.
    } finally {
      this.frameBusy = false;
    }
  }

  aboutToDisappear(): void {
    this.videoCallback = undefined;
    this.clearVideoFrame();
    if (this.signalTimer !== -1) {
      clearInterval(this.signalTimer);
      this.signalTimer = -1;
    }
    this.scrollWheelSpin = 0;
    this.scrollWheelSteps = 0;
    this.scrollWheelTouchId = -1;
    this.dragTimers.forEach((timer: number): void => {
      clearTimeout(timer);
    });
    this.dragTimers.clear();
    this.controller.setViewportObserver(undefined);
    this.controller.engine.releaseAll('leave');
    if (this.surfaceId.length > 0) {
      this.controller.unbindSurface();
    }
  }

  /** A fresh session (first connect or reconnect) owns a new surface binding. */
  onSessionChanged(): void {
    this.clearVideoFrame();
    this.bindSurface();
  }

  onHideImeSeq(): void {
    if (this.imeOpen) {
      this.clearImeFocus();
    }
  }

  /** Cursor bitmap or position arrived from the kernel. */
  onCursorSeq(): void {
    const controller = this.controller;
    this.cursorW = controller.cursorWidth;
    this.cursorH = controller.cursorHeight;
    this.cursorInkW = controller.cursorInkWidth;
    this.cursorInkH = controller.cursorInkHeight;
    this.cursorInkPixels = controller.cursorInkPixels;
    this.cursorIsText = controller.isTextCursor();
    this.cursorBitmap = controller.cursorPixelMap;
    const scale = controller.engine.viewport.scale;
    this.cursorDrawWidth = controller.cursorWidth * scale;
    this.cursorDrawHeight = controller.cursorHeight * scale;
    this.cursorOffsetX = controller.cursorHotX * scale;
    this.cursorOffsetY = controller.cursorHotY * scale;
    if (this.pointerRelative) {
      const point = controller.engine.cursorPoint();
      if (point.known) {
        this.cursorX = point.x;
        this.cursorY = point.y;
      } else {
        const vp = controller.engine.viewport;
        if (vp.ready) {
          const centre = vp.remoteToLocal(vp.remoteX + vp.remoteW / 2, vp.remoteY + vp.remoteH / 2);
          this.cursorX = centre.x;
          this.cursorY = centre.y;
        }
      }
      this.cursorVisible = true;
    } else if (controller.remoteCursorKnown) {
      const local = controller.engine.viewport.remoteToLocal(controller.remoteCursorX, controller.remoteCursorY);
      this.cursorX = local.x;
      this.cursorY = local.y;
    }
  }

  /** A cursor bitmap or position arrived from the kernel. */
  build() {
    Stack() {
      Row() {
        this.leftColumn()

        // The picture is full-bleed: no bar above or below it, only the two side columns.
        Stack() {
          XComponent({ id: 'remoteSurface', type: XComponentType.SURFACE, controller: this.surfaceController })
            .width('100%')
            .height('100%')
            .scale({ x: this.zoom, y: this.zoom, centerX: '50%', centerY: '50%' })
            .translate({ x: this.panX, y: this.panY })

          if (this.videoFrame !== undefined) {
            Image(this.videoFrame)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Contain)
              .scale({ x: this.zoom, y: this.zoom, centerX: '50%', centerY: '50%' })
              .translate({ x: this.panX, y: this.panY })
              .hitTestBehavior(HitTestMode.None)
          }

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

          // Pointer mode paints the kernel's cursor bitmap at the pointer; touch mode marks the finger.
          if (this.pointerRelative) {
            if (this.cursorBitmap !== undefined) {
              Image(this.cursorBitmap)
                .width(this.cursorDrawWidth)
                .height(this.cursorDrawHeight)
                .position({ x: this.cursorX - this.cursorOffsetX, y: this.cursorY - this.cursorOffsetY })
                .hitTestBehavior(HitTestMode.None)
            } else if (this.cursorVisible) {
              Shape() {
                Path()
                  .commands('M0 0 L0 18 L4 14 L7 21 L10 19 L7 12 L13 12 Z')
                  .fill('#FFFFFF')
                  .stroke('#000000')
                  .strokeWidth(1)
              }
              .width(16)
              .height(22)
              .position({ x: this.cursorX, y: this.cursorY })
              .hitTestBehavior(HitTestMode.None)
            }
          } else if (this.cursorVisible) {
            Circle({ width: 18, height: 18 })
              .fill('#33000000')
              .stroke('#FFFFFF')
              .strokeWidth(2)
              .position({ x: this.cursorX - 9, y: this.cursorY - 9 })
              .hitTestBehavior(HitTestMode.None)
          }

          if (this.dragging) {
            Text('拖动中')
              .fontSize(12)
              .fontColor('#1F2329')
              .backgroundColor('#FFD54F')
              .borderRadius(6)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .position({ x: 8, y: 8 })
              .hitTestBehavior(HitTestMode.None)
          }

          Stack({ alignContent: Alignment.TopEnd }) {
            this.signalIndicator()
          }
          .width('100%')
          .height('100%')
          .padding({ right: 8, top: 8 })
          .hitTestBehavior(HitTestMode.None)
        }
        .layoutWeight(1)
        .height('100%')
        .backgroundColor('#000000')
        .clip(true)
        .onAreaChange((oldValue: Area, newValue: Area) => {
          this.onViewResized(newValue.width as number, newValue.height as number);
        })

        this.rightColumn()
      }
      .width('100%')
      .height('100%')

      // Capture target for the system keyboard. Committed text goes straight to the remote,
      // so the local box stays empty and nothing typed is stored on the phone.
      TextInput({ text: this.imeText, controller: this.imeController })
          .id('remoteImeInput')
          .width(1)
          .height(1)
          .opacity(0.01)
          .position({ x: 88 + this.cursorX, y: this.cursorY })
          .focusable(true)
          .enableKeyboardOnFocus(true)
          .enablePreviewText(true)
          .onWillInsert((info: InsertValue): boolean => {
            // onWillInsert does not fire for preview or candidate operations, so insertValue is committed text.
            if (info.insertValue.length > 0 && info.insertValue !== IME_SENTINEL) {
              this.lastImeEcho = info.insertValue;
              this.lastImeEchoAt = Date.now();
              this.controller.sendText(info.insertValue);
            }
            this.restoreImeSentinel();
            return false;
          })
          .onWillDelete((info: DeleteValue): boolean => {
            this.controller.tapSideKey('backspace');
            this.restoreImeSentinel();
            return false;
          })
          .onSubmit(() => {
            this.controller.tapSideKey('enter');
          })
          .onChange((value: string, previewText?: PreviewText) => {
            const preview = previewText !== undefined ? previewText.value : '';
            if (preview.length > 0) {
              // Keep the composing text alive; clearing it cancels Chinese candidate selection.
              this.imeText = value;
              return;
            }
            const committed = this.stripImeSentinel(value);
            const echoed = committed.length > 0 && committed === this.lastImeEcho
              && Date.now() - this.lastImeEchoAt < 1000;
            if (committed.length > 0 && !echoed) {
              this.lastImeEcho = committed;
              this.lastImeEchoAt = Date.now();
              this.controller.sendText(committed);
            }
            this.restoreImeSentinel();
          })
          .onFocus(() => {
            this.imeOpen = true;
          })
          .onBlur(() => {
            this.imeOpen = false;
          })

      if (this.menuVisible) {
        this.menuPanel()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#101114')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  @Builder
  leftColumn() {
    Column() {
      SideKeyBar({
        keys: this.leftKeys,
        pressed: this.pressed,
        onKeyTouch: (keyId: SideKeyId, phase: string, touchId: number, inside: boolean): void => {
          this.handleSideKeyTouch(keyId, phase, touchId, inside);
        }
      })
    }
    .width(88)
    .height('100%')
    .padding({ top: 8, bottom: 8 })
    .backgroundColor('#D9D9D5')
  }

  @Builder
  rightColumn() {
    Row() {
        Column() {
          this.menuButton()
          this.rightScrollSlider()
          this.rightClickIconButton()
        }
      .width(44)
      .height('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      Column() {
        SideKeyBar({
          keys: this.rightKeys,
          pressed: this.pressed,
          onKeyTouch: (keyId: SideKeyId, phase: string, touchId: number, inside: boolean): void => {
            this.handleSideKeyTouch(keyId, phase, touchId, inside);
          }
        })
      }
      .width(68)
      .height('100%')
    }
    .width(128)
    .height('100%')
    .padding({ left: 8, right: 8, top: 8, bottom: 8 })
    .backgroundColor('#D9D9D5')
  }

  @Builder
  rightClickIconButton() {
    Stack({ alignContent: Alignment.Top }) {
      Column()
        .width(40)
        .height(46)
        .backgroundColor('#101010')
        .borderRadius(9)
        .translate({ y: 2 })
      Text('右\n键')
        .width(40)
        .height(46)
        .textAlign(TextAlign.Center)
        .fontSize(13)
        .lineHeight(15)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')
        .linearGradient({
          angle: 180,
          colors: this.rightIconPressed
            ? [['#245F55', 0], ['#1B4A41', 1]]
            : [['#4DB5A4', 0], ['#2E8B7A', 0.55], ['#1D5E54', 1]]
        })
        .border({ width: 1, color: '#7ACABB' })
        .borderRadius(9)
        .shadow({
          radius: this.rightIconPressed ? 1 : 3,
          color: '#00000088',
          offsetX: 0,
          offsetY: this.rightIconPressed ? 1 : 2
        })
        .translate({ y: this.rightIconPressed ? 2 : 0 })
        .onTouch((event: TouchEvent) => {
          const changed = event.changedTouches;
          for (let index = 0; index < changed.length; index++) {
            const touch = changed[index];
            if (touch.type === TouchType.Down) {
              this.rightIconPressed = true;
              this.handleSideKeyTouch('rightClick', 'down', touch.id, true);
            } else if (touch.type === TouchType.Up) {
              this.rightIconPressed = false;
              this.handleSideKeyTouch('rightClick', 'up', touch.id, true);
            } else if (touch.type === TouchType.Cancel) {
              this.rightIconPressed = false;
              this.handleSideKeyTouch('rightClick', 'cancel', touch.id, false);
            }
          }
        })
    }
    .width(42)
    .height(48)
  }

  @Builder
  signalIndicator() {
    Row({ space: 6 }) {
      Row({ space: 3 }) {
        Column().width(4).height(5).borderRadius(1).backgroundColor(this.signalBarColor(1))
        Column().width(4).height(9).borderRadius(1).backgroundColor(this.signalBarColor(2))
        Column().width(4).height(13).borderRadius(1).backgroundColor(this.signalBarColor(3))
        Column().width(4).height(17).borderRadius(1).backgroundColor(this.signalBarColor(4))
      }
      .height(18)
      .alignItems(VerticalAlign.Bottom)
      if (this.signalLevel === 0) {
        Text('✗')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FF4D4F')
      }
    }
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    .backgroundColor('#73000000')
    .borderRadius(10)
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  rightScrollSlider() {
    Column() {
      Stack({ alignContent: Alignment.Center }) {
        // Outer shell: the wheel sits recessed inside it, like a mouse body.
        Column()
          .width(38)
          .height(120)
          .linearGradient({ angle: 180, colors: [['#33363B', 0], ['#191B1E', 0.45], ['#08090B', 1]] })
          .border({ width: 1, color: '#44484F' })
          .borderRadius(14)
          .shadow({ radius: 4, color: '#000000AA', offsetX: 0, offsetY: 2 })
        // Beveled rim so the shell visibly wraps around the wheel.
        Column()
          .width(34)
          .height(114)
          .linearGradient({ angle: 180, colors: [['#000000', 0], ['#1D2024', 0.5], ['#000000', 1]] })
          .borderRadius(15)
        Column()
          .width(30)
          .height(104)
          .linearGradient({ angle: 180, colors: [['#000000', 0], ['#0A0B0D', 0.5], ['#000000', 1]] })
          .border({ width: 1, color: '#0E1013' })
          .borderRadius(14)
        // Axle groove: the shell is cut back here so the pin looks embedded.
        Row()
          .width(30)
          .height(14)
          .linearGradient({ angle: 180, colors: [['#000000', 0], ['#272B30', 0.55], ['#000000', 1]] })
          .borderRadius(7)
        // Axle: only the sliver between the wheel and the shell is visible.
        Row()
          .width(30)
          .height(6)
          .linearGradient({ angle: 180, colors: [['#6E747B', 0], ['#E3E7EB', 0.5], ['#6E747B', 1]] })
          .borderRadius(3)
        // Bottom lip gives the wheel the same physical thickness as the keycaps.
        Column()
          .width(25)
          .height(98)
          .backgroundColor('#000000')
          .borderRadius(13)
          .translate({ y: 3 })
        Column()
          .width(25)
          .height(98)
          .linearGradient({ angle: 90, colors: [['#050506', 0], ['#34383D', 0.42], ['#1B1D21', 0.75], ['#020203', 1]] })
          .border({ width: 1, color: '#4A4F55' })
          .borderRadius(13)
        Stack({ alignContent: Alignment.Center }) {
          Column({ space: 6 }) {
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
            Column().width(19).height(2).backgroundColor('#A6ACB2').borderRadius(1)
          }
          .justifyContent(FlexAlign.Center)
          .translate({ y: this.scrollWheelSpin })
        }
        .width(21)
        .height(88)
        .clip(true)
        .borderRadius(10)
      }
      .width(42)
      .height(124)
      .onTouch((event: TouchEvent) => {
        this.handleScrollWheelTouch(event);
      })
    }
    .width(44)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  menuButton() {
    Stack({ alignContent: Alignment.Top }) {
      Column()
        .width(36)
        .height(36)
        .backgroundColor('#101010')
        .borderRadius(8)
        .translate({ y: 2 })
      Text('☰')
        .width(36)
        .height(36)
        .textAlign(TextAlign.Center)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .linearGradient({
          angle: 180,
          colors: this.menuPressed
            ? [['#D96A16', 0], ['#B8540B', 1]]
            : [['#FFA24D', 0], ['#FF7A1A', 0.55], ['#D95F0C', 1]]
        })
        .border({ width: 1, color: this.menuPressed ? '#E58A45' : '#FFC38A' })
        .borderRadius(8)
        .shadow({
          radius: this.menuPressed ? 1 : 3,
          color: '#00000088',
          offsetX: 0,
          offsetY: this.menuPressed ? 1 : 2
        })
        .translate({ y: this.menuPressed ? 2 : 0 })
        .onTouch((event: TouchEvent) => {
          const changed = event.changedTouches;
          for (let index = 0; index < changed.length; index++) {
            const touch = changed[index];
            this.menuPressed = touch.type !== TouchType.Up && touch.type !== TouchType.Cancel;
          }
        })
        .onClick(() => {
          this.menuVisible = true;
        })
    }
    .width(36)
    .height(38)
  }
  @Builder
  modeSelector() {
    Row() {
      Text('指针')
        .layoutWeight(1)
        .height(30)
        .textAlign(TextAlign.Center)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pointerRelative ? '#FFFFFF' : '#9AA0A6')
        .backgroundColor(this.pointerRelative ? '#2A5BD7' : '#00000000')
        .borderRadius(15)
        .onClick(() => {
          this.setPointerMode(true);
        })
      Text('触摸')
        .layoutWeight(1)
        .height(30)
        .textAlign(TextAlign.Center)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pointerRelative ? '#9AA0A6' : '#FFFFFF')
        .backgroundColor(this.pointerRelative ? '#00000000' : '#2A5BD7')
        .borderRadius(15)
        .onClick(() => {
          this.setPointerMode(false);
        })
    }
    .width('100%')
    .height(38)
    .padding(4)
    .backgroundColor('#2E3135')
    .borderRadius(19)
  }

  @Builder
  menuPanel() {
    Stack({ alignContent: Alignment.End }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.menuVisible = false;
        })
      Column() {
        Row() {
          Text('菜单')
            .fontSize(16)
            .fontColor('#E8EAED')
          Blank()
          Text('✕')
            .fontSize(16)
            .fontColor('#9AA0A6')
            .padding(6)
            .onClick(() => {
              this.menuVisible = false;
            })
        }
        .width('100%')
        .padding({ bottom: 8 })

        Scroll() {
          Column({ space: 10 }) {
            Column({ space: 6 }) {
              Text('会话')
                .fontSize(12)
                .fontColor('#9AA0A6')
                .width('100%')
              Text(this.sessionLabel())
                .fontSize(12)
                .fontColor('#C8CBD0')
                .width('100%')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('光标 ' + this.cursorW + 'x' + this.cursorH + ' 墨迹 ' + this.cursorInkW + 'x' + this.cursorInkH +
                (this.cursorIsText ? ' · 输入框' : ' · 非输入') + '｜' + this.imeDebug)
                .fontSize(11)
                .fontColor('#7F8489')
                .width('100%')
                .maxLines(2)
              Text('墨迹像素 ' + this.cursorInkPixels)
                .fontSize(11)
                .fontColor('#7F8489')
                .width('100%')
              if (this.banner.length > 0) {
                Text(this.banner)
                  .fontSize(12)
                  .fontColor('#FFDAD6')
                  .width('100%')
                  .maxLines(3)
              }
            }
            .width('100%')
            .padding(10)
            .backgroundColor('#26282C')
            .borderRadius(10)

            Column({ space: 8 }) {
              Text('显示与操控')
                .fontSize(12)
                .fontColor('#9AA0A6')
                .width('100%')
              this.modeSelector()
              Row({ space: 8 }) {
                Text('双击自动弹键盘')
                  .fontSize(12)
                  .fontColor('#C8CBD0')
                  .layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.autoImeOnDoubleTap })
                  .onChange((isOn: boolean) => {
                    this.autoImeOnDoubleTap = isOn;
                  })
              }
              .width('100%')
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .backgroundColor('#323438')
              .borderRadius(8)
              Text(this.autoImeOnDoubleTap
                ? '双击输入框区域会弹出手机键盘'
                : '双击输入框区域不会自动弹键盘，可用 ⌨ 键')
                .fontSize(11)
                .fontColor('#7F8489')
                .width('100%')
            }
            .width('100%')
            .padding(10)
            .backgroundColor('#2B2D31')
            .borderRadius(10)

            Column({ space: 8 }) {
              Text('隐私与安全')
                .fontSize(12)
                .fontColor('#9AA0A6')
                .width('100%')
              Row({ space: 8 }) {
                Text('隐私模式')
                  .fontSize(12)
                  .fontColor('#C8CBD0')
                  .layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.privacyOn })
                  .onChange((isOn: boolean) => {
                    const error = this.controller.setPrivacyMode(isOn);
                    this.privacyOn = this.controller.privacyMode;
                    this.privacyHint = error;
                  })
              }
              .width('100%')
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .backgroundColor('#323438')
              .borderRadius(8)
              Text(this.privacyHint.length > 0
                ? this.privacyHint
                : (this.privacyOn
                  ? '被控端显示器将保持黑屏，仅本机可看到画面'
                  : '被控端显示器正常显示'))
                .fontSize(11)
                .fontColor(this.privacyHint.length > 0 ? '#FFDAD6' : '#7F8489')
                .width('100%')
              Row({ space: 8 }) {
                Text('断开后锁屏')
                  .fontSize(12)
                  .fontColor('#C8CBD0')
                  .layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.lockOnDisconnect })
                  .onChange((isOn: boolean) => {
                    this.lockOnDisconnect = isOn;
                    this.controller.setLockOnDisconnect(isOn);
                  })
              }
              .width('100%')
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .backgroundColor('#323438')
              .borderRadius(8)
              Text(this.lockOnDisconnect
                ? '断开连接时锁定被控端屏幕'
                : '断开连接时不锁定被控端')
                .fontSize(11)
                .fontColor('#7F8489')
                .width('100%')
            }
            .width('100%')
            .padding(10)
            .backgroundColor('#2B2D31')
            .borderRadius(10)

            if (this.saveOffer) {
              Column({ space: 8 }) {
                Text('设备')
                  .fontSize(12)
                  .fontColor('#9AA0A6')
                  .width('100%')
                Row() {
                  this.saveButton()
                }
                .width('100%')
                .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                .backgroundColor('#323438')
                .borderRadius(8)
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#2E3034')
              .borderRadius(10)
            }

            Column({ space: 8 }) {
              Text('操作')
                .fontSize(12)
                .fontColor('#9AA0A6')
                .width('100%')
              Row({ space: 8 }) {
                this.disconnectButton()
                this.reconnectButton()
              }
              .width('100%')
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .backgroundColor('#24262A')
              .borderRadius(8)
            }
            .width('100%')
            .padding(10)
            .backgroundColor('#212327')
            .borderRadius(10)
          }
          .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)

        Text('点左侧空白处关闭')
          .fontSize(11)
          .fontColor('#9AA0A6')
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 8 })
      }
      .width(280)
      .height('100%')
      .padding({ left: 14, right: 14, top: 20, bottom: 16 })
      .backgroundColor('#1F2024')
      .borderRadius({ topLeft: 16, bottomLeft: 16 })
      .shadow({ radius: 12, color: '#000000AA', offsetX: -3, offsetY: 0 })
      .transition(TransitionEffect.move(TransitionEdge.END).animation({ duration: 200 }))
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  saveButton() {
    Text('保存设备')
      .width(68)
      .height(40)
      .textAlign(TextAlign.Center)
      .fontSize(12)
      .fontColor('#E8EAED')
      .backgroundColor('#2E2F33')
      .borderRadius(8)
      .onClick(() => {
        this.onSaveDevice();
      })
  }

  @Builder
  disconnectButton() {
    Text('断开')
      .layoutWeight(1)
      .height(40)
      .textAlign(TextAlign.Center)
      .fontSize(13)
      .fontColor('#FFDAD6')
      .backgroundColor('#5C1F1A')
      .borderRadius(8)
      .onClick(() => {
        this.onDisconnect();
      })
  }

  @Builder
  reconnectButton() {
    Text('重连')
      .layoutWeight(1)
      .height(40)
      .textAlign(TextAlign.Center)
      .fontSize(13)
      .fontColor('#D9E2FF')
      .backgroundColor('#22315C')
      .borderRadius(8)
      .onClick(() => {
        this.menuVisible = false;
        this.onReconnect();
      })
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

  /** Wheel stays on its horizontal axle; flicking up or down spins it in place and steps the wheel. */
  private handleScrollWheelTouch(event: TouchEvent): void {
    const changed = event.changedTouches;
    for (let index = 0; index < changed.length; index++) {
      const touch = changed[index];
      if (touch.type === TouchType.Down) {
        this.scrollWheelTouchId = touch.id;
        this.scrollWheelStartY = touch.y;
        this.scrollWheelSteps = 0;
        this.scrollWheelSpin = 0;
      } else if (touch.type === TouchType.Move) {
        if (touch.id !== this.scrollWheelTouchId) {
          continue;
        }
        const displacement = this.scrollWheelStartY - touch.y;
        const pitch = 8;
        // Ridges travel with the finger: dragging up pushes the texture up.
        this.scrollWheelSpin = -(displacement % pitch);
        const steps = Math.trunc(displacement / 15);
        if (steps !== this.scrollWheelSteps) {
          const direction = steps > this.scrollWheelSteps ? 1 : -1;
          let remaining = Math.abs(steps - this.scrollWheelSteps);
          while (remaining > 0) {
            this.controller.engine.wheel(0, direction);
            remaining--;
          }
          Haptics.tap(6);
          this.scrollWheelSteps = steps;
        }
      } else if (touch.type === TouchType.Up || touch.type === TouchType.Cancel) {
        if (touch.id !== this.scrollWheelTouchId) {
          continue;
        }
        this.scrollWheelTouchId = -1;
        this.scrollWheelSteps = 0;
        this.scrollWheelSpin = 0;
      }
    }
  }

  private handleDesktopTouch(event: TouchEvent): void {
    const engine = this.controller.engine;
    const changed = event.changedTouches;
    for (let index = 0; index < changed.length; index++) {
      const touch = changed[index];
      const sample: DesktopTouch = { id: touch.id, x: touch.x, y: touch.y };
        if (touch.type === TouchType.Down) {
          engine.desktopDown(sample);
          this.scheduleDrag(sample);
        } else if (touch.type === TouchType.Move) {
          engine.desktopMove(sample);
        } else if (touch.type === TouchType.Up) {
          this.clearDragTimer(touch.id);
          this.dragging = false;
          engine.desktopUp(sample);
          const now = Date.now();
          const doubleTap = now - this.lastTapAt <= 350
            && Math.hypot(touch.x - this.lastTapX, touch.y - this.lastTapY) <= 24;
          this.lastTapAt = now;
          this.lastTapX = touch.x;
          this.lastTapY = touch.y;
          if (doubleTap && this.autoImeOnDoubleTap && this.controller.isTextCursor()) {
            this.openIme();
          }
        } else {
        this.clearDragTimer(touch.id);
        this.dragging = false;
        engine.desktopCancel(sample);
      }
      this.updateCursorMarker(touch);
    }
  }

  /** Hold still long enough and the touch becomes a mouse drag, not a click. */
  private scheduleDrag(touch: DesktopTouch): void {
    this.clearDragTimer(touch.id);
    const delay = this.controller.engine.dragDelay();
    if (delay <= 0) {
      return;
    }
    const timer = setTimeout((): void => {
      this.dragTimers.delete(touch.id);
      if (this.controller.engine.beginDrag(touch.id)) {
        this.dragging = true;
      }
    }, delay);
    this.dragTimers.set(touch.id, timer);
  }

  private clearDragTimer(touchId: number): void {
    const timer = this.dragTimers.get(touchId);
    if (timer !== undefined) {
      clearTimeout(timer);
      this.dragTimers.delete(touchId);
    }
  }

  /** Touch mode marks where the finger is; pointer mode keeps the marker on the virtual pointer. */
  private updateCursorMarker(touch: DesktopTouch): void {
    if (this.pointerRelative) {
      const point = this.controller.engine.cursorPoint();
      if (point.known) {
        this.cursorX = point.x;
        this.cursorY = point.y;
        this.cursorVisible = true;
      }
      return;
    }
    this.cursorX = touch.x;
    this.cursorY = touch.y;
    this.cursorVisible = true;
  }

  private setPointerMode(relative: boolean): void {
    this.pointerRelative = relative;
    this.controller.engine.setPointerMode(relative ? 'relative' : 'absolute');
    this.cursorVisible = false;
  }

  private handleSideKeyTouch(keyId: SideKeyId, phase: string, touchId: number, inside: boolean): void {
    const engine = this.controller.engine;
    if (phase === 'down') {
      Haptics.tap(10);
    }
    if (keyId === 'ime') {
      if (phase === 'up' && inside) {
        this.openIme();
      }
      this.markPressed(keyId, phase === 'down' || phase === 'move');
      return;
    }
    if (keyId === 'showDesktop') {
      if (phase === 'up' && inside) {
        engine.showDesktop();
      }
      this.markPressed(keyId, phase === 'down' || phase === 'move');
      return;
    }
    if (keyId === 'showAllWindows') {
      if (phase === 'up' && inside) {
        engine.showAllWindows();
      }
      this.markPressed(keyId, phase === 'down' || phase === 'move');
      return;
    }
    if (this.pointerRelative && keyId === 'rightClick') {




      // Pointer mode: the right button is a real right click at the pointer, not a latch.
      if (phase === 'up') {
        this.markPressed(keyId, false);
        if (inside) {
          engine.tapRightAtCursor();
        }
      } else if (phase === 'down') {
        this.markPressed(keyId, true);
      } else if (phase === 'cancel') {
        this.markPressed(keyId, false);
      }
      return;
    }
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

  private sampleSignalState(): void {
    this.signalLevel = this.controller.sampleSignal().level;
  }

  private signalBarColor(index: number): string {
    if (this.signalLevel === 0) {
      return '#9AA0A6';
    }
    if (index > this.signalLevel) {
      return '#9AA0A6';
    }
    if (this.signalLevel >= 4) {
      return '#35C759';
    }
    if (this.signalLevel === 3) {
      return '#FFC53D';
    }
    return '#FF4D4F';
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

  private restoreImeSentinel(): void {
    // Setting the same sentinel again is a no-op in ArkUI, so the field keeps the typed text and
    // the next commit would resend it. Clear first, then put the sentinel back on the next turn.
    this.imeText = '';
    setTimeout((): void => {
      this.imeText = IME_SENTINEL;
      try {
        this.imeController.caretPosition(IME_SENTINEL.length);
      } catch (error) {
      }
    }, 0);
  }

  private stripImeSentinel(value: string): string {
    if (value.length === 0) {
      return '';
    }
    return value.split(IME_SENTINEL).join('');
  }

  /** Fallback button: bring up the phone keyboard regardless of the remote cursor shape. */
  private openIme(): void {
    this.requestImeFocus();
  }

  /** Let the input's position follow the pointer first, then focus so the page pans the field above the keyboard. */
  private requestImeFocus(): void {
    setTimeout((): void => {
      try {
        this.getUIContext().getFocusController().requestFocus('remoteImeInput');
        this.imeDebug = '已请求键盘';
      } catch (error) {
        this.imeDebug = '请求焦点失败';
      }
    }, 0);
  }

  /** Clicking a text field (kernel cursor is an I-beam) opens the soft keyboard automatically. */
  private maybeOpenIme(): void {
    if (this.imeOpen) {
      return;
    }
    if (!this.controller.isTextCursor()) {
      this.imeDebug = '未识别输入框 ' + this.cursorW + 'x' + this.cursorH;
      return;
    }
    this.imeDebug = '识别为输入框，请求键盘';
    this.requestImeFocus();
  }

  private clearImeFocus(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (error) {
      // nothing focused
    }
  }
}
