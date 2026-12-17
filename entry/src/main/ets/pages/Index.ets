import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { AppController, AppListener, AppPhase } from '../model/AppController';
import { DeviceRecord, ServerConfigData, SessionInfo } from '../model/Models';
import { ControlView } from '../view/ControlView';
import { LocalStore } from '../model/Stores';
import { POLICY_REVISION, POLICY_TEXT } from '../model/PrivacyPolicy';
import { ManageView } from '../view/ManageView';

/** Root page: the management page (connect / settings) and the full-screen control page. */
@Entry
@Component
struct Index {
  @State @Watch('onScreenChanged') screen: string = 'manage';
  @State tab: string = 'connect';
  @State phase: string = 'idle';
  @State statusText: string = '';
  @State errorText: string = '';
  @State noticeText: string = '';
  @State warningText: string = '';
  @State needsSettings: boolean = false;
  @State devices: DeviceRecord[] = [];
  @State onlineIds: string[] = [];
  @State private accepted: boolean = false;
  @State private readingPolicy: boolean = false;
  @State private privacyError: string = '';
  private consentStore: LocalStore = new LocalStore();
  private presenceTimer: number = -1;
  @State server: ServerConfigData = new ServerConfigData();
  @State session: SessionInfo = new SessionInfo();
  @State controlAllowed: boolean = true;
  @State targetInput: string = '';
  @State passwordVisible: boolean = false;
  @State passwordMessage: string = '';
  @State passwordError: string = '';
  @State passwordInput: string = '';
  @State rememberPassword: boolean = false;
  @State twoFactorVisible: boolean = false;
  @State twoFactorMessage: string = '';
  @State twoFactorInput: string = '';
  @State confirmVisible: boolean = false;
  @State confirmDevice: DeviceRecord = new DeviceRecord();
  @State exitVisible: boolean = false;
  @State endVisible: boolean = false;
  @State endMessage: string = '';
  @State saveVisible: boolean = false;
  @State saveAlias: string = '';
  @State saveError: string = '';
  @State saveOffer: boolean = false;
  @State banner: string = '';
  @State imeOpen: boolean = false;
  @State hideImeSeq: number = 0;
  @State cursorSeq: number = 0;
  @State reconnectActive: boolean = false;
  @State reconnectAttempt: number = 0;
  private reconnectTimer: number = -1;
  private reconnectTarget: string = '';
  private reconnectSaved: DeviceRecord | undefined = undefined;
  private manualReconnectPending: boolean = false;
  private userStopped: boolean = false;
  private controller: AppController = AppController.get();
  private lastConnectInput: string = '';
  private pendingSaved: DeviceRecord | undefined = undefined;

  private listener: AppListener = {
    onPhaseChanged: (phase: AppPhase, status: string, error: string): void => {
      this.phase = phase;
      this.statusText = status;
      this.errorText = error;
      this.needsSettings = error.startsWith('请先设置');
      this.warningText = this.controller.warning;
      if (phase === 'idle' || phase === 'failed') {
        this.passwordVisible = false;
        this.passwordInput = '';
        this.twoFactorVisible = false;
        this.twoFactorInput = '';
      }
      if (phase === 'connected') {
        this.stopReconnect();
      } else if (phase === 'failed' && this.reconnectActive) {
        this.scheduleReconnectAttempt(1800);
      }
    },
    onPasswordRequired: (message: string, retry: boolean): void => {
      this.stopReconnect();
      this.passwordMessage = message;
      this.passwordError = retry ? '密码不正确，请重新输入' : '';
      this.passwordInput = '';
      this.passwordVisible = true;
    },
    onTwoFactorRequired: (message: string): void => {
      this.twoFactorMessage = message;
      this.twoFactorInput = '';
      this.twoFactorVisible = true;
    },
    onSessionReady: (info: SessionInfo): void => {
      this.session = info;
      this.controlAllowed = true;
      this.errorText = '';
      this.statusText = '';
      this.noticeText = '';
      this.banner = info.remoteSizeKnown ? '' : '未取得远端分辨率，触控定位可能不准。';
      this.saveOffer = !this.controller.isTargetSaved();
      this.screen = 'control';
      this.userStopped = false;
    },
    onSessionEnded: (reason: string, unexpected: boolean, wasConnected: boolean): void => {
      this.passwordVisible = false;
      this.passwordInput = '';
      this.twoFactorVisible = false;
      this.twoFactorInput = '';
      this.imeOpen = false;
      this.session = new SessionInfo();
      this.saveOffer = false;
      if (this.reconnectActive || this.manualReconnectPending) {
        return;
      }
      if (this.screen === 'control' && !this.userStopped && this.lastConnectInput.length > 0 &&
        (unexpected || !wasConnected)) {
        this.startReconnect(reason);
        return;
      }
      if (this.screen === 'control') {
        this.screen = 'manage';
        this.tab = 'connect';
        if (unexpected) {
          this.endMessage = reason;
          this.endVisible = true;
        } else {
          this.noticeText = '已断开连接';
        }
      }
    },
    onDevicesChanged: (devices: DeviceRecord[]): void => {
      this.devices = devices;
      this.saveOffer = this.screen === 'control' && !this.controller.isTargetSaved();
      this.refreshPresence();
    },
    onServerChanged: (config: ServerConfigData): void => {
      this.server = config;
    },
    onControlPermissionChanged: (allowed: boolean): void => {
      this.controlAllowed = allowed;
    },
    onNotice: (message: string): void => {
      this.banner = message;
    },
    onCursorChanged: (): void => {
      this.cursorSeq += 1;
    }
  };

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext();
    if (context !== undefined && this.consentStore.open(context) &&
      this.consentStore.hasConsent(POLICY_REVISION)) {
      this.startRemote();
    }
  }

  private acceptPrivacy(): void {
    const context = this.getUIContext().getHostContext();
    if (context === undefined || !this.consentStore.open(context) ||
      !this.consentStore.acceptPolicy(POLICY_REVISION)) {
      this.privacyError = '无法保存选择，请检查手机存储空间后重试。';
      return;
    }
    this.startRemote();
  }

  private declinePrivacy(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (context !== undefined) {
      context.terminateSelf().catch((): void => {
        this.privacyError = '未启用远控服务。请用系统返回键退出。';
      });
    }
  }

  private startRemote(): void {
    if (this.accepted) {
      return;
    }
    this.accepted = true;
    this.controller.attach(this.listener);
    const context = this.getUIContext().getHostContext();
    if (context !== undefined) {
      this.controller.start(context);
    } else {
      this.errorText = '无法取得应用上下文';
    }
    this.devices = this.controller.devices.slice();
    this.server = this.controller.server;
    this.warningText = this.controller.warning;
    this.applyScreenChrome();
    this.refreshPresence();
    this.presenceTimer = setInterval((): void => {
      this.refreshPresence();
    }, 6000);
  }

  private refreshPresence(): void {
    this.onlineIds = this.controller.readyDevices();
  }

  /** The management page stays portrait; the control page turns the phone into a landscape screen. */
  onScreenChanged(): void {
    this.applyScreenChrome();
  }

  private applyScreenChrome(): void {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      return;
    }
    const control = this.screen === 'control';
    window.getLastWindow(context)
      .then((win: window.Window): void => {
        win.setPreferredOrientation(control ? window.Orientation.LANDSCAPE : window.Orientation.PORTRAIT)
          .catch((): void => {
          });
        win.setWindowLayoutFullScreen(control).catch((): void => {
        });
        const bars: window.SystemBarProperties = {
          statusBarColor: control ? '#000000' : '#FFFFFF',
          statusBarContentColor: control ? '#FFFFFF' : '#000000',
          navigationBarColor: control ? '#000000' : '#FFFFFF',
          navigationBarContentColor: control ? '#FFFFFF' : '#000000'
        };
        win.setWindowSystemBarProperties(bars).catch((): void => {
        });
      })
      .catch((): void => {
      });
  }

  aboutToDisappear(): void {
    if (!this.accepted) {
      return;
    }
    this.accepted = false;
    if (this.presenceTimer !== -1) {
      clearInterval(this.presenceTimer);
      this.presenceTimer = -1;
    }
    this.stopReconnect();
    this.controller.shutdown();
    this.controller.detach();
  }

  onPageHide(): void {
    if (this.accepted) {
      this.controller.onBackground();
    }
  }

  onBackPress(): boolean {
    if (this.readingPolicy) {
      this.readingPolicy = false;
      return true;
    }
    if (!this.accepted) {
      return false;
    }
    if (this.passwordVisible) {
      this.passwordVisible = false;
      this.passwordInput = '';
      return true;
    }
    if (this.twoFactorVisible) {
      this.twoFactorVisible = false;
      this.twoFactorInput = '';
      return true;
    }
    if (this.confirmVisible) {
      this.confirmVisible = false;
      return true;
    }
    if (this.saveVisible) {
      this.saveVisible = false;
      return true;
    }
    if (this.endVisible) {
      this.endVisible = false;
      return true;
    }
    if (this.exitVisible) {
      this.exitVisible = false;
      return true;
    }
    if (this.screen === 'control') {
      if (this.imeOpen) {
        this.hideImeSeq += 1;
        return true;
      }
      this.exitVisible = true;
      return true;
    }
    if (this.tab === 'settings') {
      this.tab = 'connect';
      return true;
    }
    return false;
  }

  @Builder
  privacyPrompt() {
    Column({ space: 16 }) {
      Text('欢迎使用共序远控')
        .fontSize(21).fontWeight(FontWeight.Bold).fontColor('#17233C')
      Scroll() {
        Column({ space: 10 }) {
          Text('使用前，请阅读《隐私政策》。仅连接你本人拥有或已获授权的电脑。')
            .width('100%').fontSize(16).fontColor('#25334B')
          Text('连接时，RustDesk 组件会与指定的电脑或服务器交换连接信息，传输远程画面、键鼠操作和输入内容。连接设置和保存的设备留在本机，勾选记住密码后组件可保存凭据。振动用于操作反馈。')
            .width('100%').fontSize(15).fontColor('#40516B')
          Button('查看《隐私政策》')
            .fontSize(16).fontColor('#204FBF').backgroundColor('#EFF4FF')
            .onClick(() => { this.readingPolicy = true; })
          if (this.privacyError.length > 0) {
            Text(this.privacyError).fontColor('#B3261E').fontSize(14)
          }
        }.width('100%')
      }.constraintSize({ maxHeight: '65%' })
      Row({ space: 12 }) {
        Button('不同意并退出').layoutWeight(1).height(46).fontSize(15)
          .backgroundColor('#EBEFF5').fontColor('#26364D')
          .onClick(() => { this.declinePrivacy(); })
        Button('同意并继续').layoutWeight(1).height(46).fontSize(15)
          .backgroundColor('#2A5BD7').fontColor(Color.White)
          .onClick(() => { this.acceptPrivacy(); })
      }.width('100%')
    }
    .padding(20).width('92%').constraintSize({ maxWidth: 460, maxHeight: '95%' })
    .borderRadius(22).backgroundColor(Color.White)
  }

  @Builder
  policyPage() {
    Column({ space: 12 }) {
      Text('共序远控 隐私政策').fontSize(20).fontWeight(FontWeight.Bold).fontColor('#17233C')
      Scroll() {
        Text(POLICY_TEXT).fontSize(16).lineHeight(26).fontColor('#25334B').width('100%')
      }.layoutWeight(1).width('100%').scrollBar(BarState.Auto)
      Button('返回').height(44).width('100%').backgroundColor('#2A5BD7')
        .onClick(() => { this.readingPolicy = false; })
    }.padding(20).width('100%').height('100%').backgroundColor(Color.White)
  }

  build() {
    Stack() {
      if (!this.accepted) {
        Column().width('100%').height('100%').backgroundColor('#384760')
        this.privacyPrompt()
      } else if (this.screen === 'control') {
        ControlView({
          session: this.session,
          controlAllowed: this.controlAllowed,
          saveOffer: this.saveOffer,
          banner: this.banner,
          imeOpen: this.imeOpen,
          hideImeSeq: this.hideImeSeq,
          cursorSeq: this.cursorSeq,
          onDisconnect: (): void => {
            this.exitVisible = true;
          },
          onReconnect: (): void => {
            this.manualReconnect();
          },
          onSaveDevice: (): void => {
            this.saveAlias = '';
            this.saveError = '';
            this.saveVisible = true;
          }
        })
      } else {
        ManageView({
          onPrivacy: (): void => { this.readingPolicy = true; },
          devices: this.devices,
          onlineIds: this.onlineIds,
          server: this.server,
          phase: this.phase,
          statusText: this.statusText,
          errorText: this.errorText,
          noticeText: this.noticeText,
          warningText: this.warningText,
          initError: this.controller.initError,
          needsSettings: this.needsSettings,
          targetInput: this.targetInput,
          tab: this.tab,
          onConnect: (raw: string, saved?: DeviceRecord): void => {
            this.handleConnect(raw, saved);
          },
          onCancel: (): void => {
            this.controller.cancelConnect();
          },
          onShowPassword: (): void => {
            this.passwordError = '';
            this.passwordVisible = true;
          },
          onSaveServer: (config: ServerConfigData): string => this.handleSaveServer(config),
          onRename: (id: string, alias: string): void => {
            this.controller.renameDevice(id, alias);
          },
          onRemove: (id: string): void => {
            this.controller.removeDevice(id);
          }
        })
      }

      if (this.screen === 'control' &&
        (this.reconnectActive || this.phase === 'connecting' || this.phase === 'authenticating')) {
        this.connectingOverlay()
      }
      if (this.passwordVisible) {
        this.passwordPanel()
      }
      if (this.twoFactorVisible) {
        this.twoFactorPanel()
      }
      if (this.confirmVisible) {
        this.confirmPanel()
      }
      if (this.exitVisible) {
        this.exitPanel()
      }
      if (this.endVisible) {
        this.endPanel()
      }
      if (this.saveVisible) {
        this.savePanel()
      }
      if (this.readingPolicy) {
        this.policyPage()
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  connectingOverlay() {
    Column() {
      Column({ space: 12 }) {
        LoadingProgress()
          .width(48)
          .height(48)
          .color('#FF7A1A')
        Text(this.overlayText())
          .fontSize(14)
          .fontColor('#FFFFFF')
          .textAlign(TextAlign.Center)
        Button(this.reconnectActive ? '停止重连' : '取消')
          .fontSize(13)
          .fontColor('#FFFFFF')
          .height(32)
          .padding({ left: 18, right: 18 })
          .backgroundColor('#33FFFFFF')
          .onClick(() => {
            this.userStopped = true;
            this.stopReconnect();
            this.controller.cancelConnect();
            this.screen = 'manage';
            this.tab = 'connect';
          })
      }
      .padding({ left: 30, right: 30, top: 22, bottom: 22 })
      .backgroundColor('#E61B1D1F')
      .borderRadius(16)
      .border({ width: 1, color: '#33FFFFFF' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
    .hitTestBehavior(HitTestMode.Block)
  }

  private overlayText(): string {
    if (this.reconnectActive) {
      if (this.reconnectAttempt > 0) {
        return '正在重新连接（第 ' + this.reconnectAttempt + ' 次重试）';
      }
      return '正在重新连接…';
    }
    if (this.phase === 'authenticating') {
      return '正在验证身份…';
    }
    return '正在连接…';
  }

  @Builder
  panelBackdrop() {
    Column()
      .width('100%')
      .height('100%')
      .backgroundColor('#66000000')
  }

  @Builder
  passwordPanel() {
    Stack() {
      this.panelBackdrop()
      Column({ space: 12 }) {
        Text('需要密码')
          .fontSize(16)
          .fontColor('#1F2329')
          .width('100%')
        if (this.passwordMessage.length > 0) {
          Text(this.passwordMessage)
            .fontSize(13)
            .fontColor('#5F6368')
            .width('100%')
        }
        if (this.passwordError.length > 0) {
          Text(this.passwordError)
            .fontSize(13)
            .fontColor('#B3261E')
            .width('100%')
        }
        TextInput({ placeholder: '输入远程密码', text: this.passwordInput })
          .type(InputType.Password)
          .height(44)
          .fontSize(15)
          .backgroundColor('#F5F6F8')
          .borderRadius(10)
          .onChange((value: string) => {
            this.passwordInput = value;
          })
          .onSubmit(() => {
            this.submitPassword();
          })
        Row({ space: 6 }) {
          Checkbox({ name: 'rememberPassword', group: 'password' })
            .select(this.rememberPassword)
            .width(20)
            .height(20)
            .onChange((value: boolean) => {
              this.rememberPassword = value;
            })
          Text('记住密码（由内核加密保存，本应用不保存）')
            .fontSize(12)
            .fontColor('#5F6368')
            .layoutWeight(1)
        }
        .width('100%')
        Row({ space: 12 }) {
          Button('稍后')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .fontColor('#1F2329')
            .backgroundColor('#E4E6EA')
            .onClick(() => {
              this.passwordVisible = false;
              this.passwordInput = '';
            })
          Button('验证')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .backgroundColor('#2A5BD7')
            .onClick(() => {
              this.submitPassword();
            })
        }
        .width('100%')
      }
      .width('86%')
      .padding(20)
      .backgroundColor('#FFFFFF')
      .borderRadius(14)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  twoFactorPanel() {
    Stack() {
      this.panelBackdrop()
      Column({ space: 12 }) {
        Text('两步验证')
          .fontSize(16)
          .fontColor('#1F2329')
          .width('100%')
        if (this.twoFactorMessage.length > 0) {
          Text(this.twoFactorMessage)
            .fontSize(13)
            .fontColor('#5F6368')
            .width('100%')
        }
        TextInput({ placeholder: '输入验证码', text: this.twoFactorInput })
          .height(44)
          .fontSize(15)
          .backgroundColor('#F5F6F8')
          .borderRadius(10)
          .onChange((value: string) => {
            this.twoFactorInput = value;
          })
          .onSubmit(() => {
            this.submitTwoFactor();
          })
        Row({ space: 12 }) {
          Button('取消')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .fontColor('#1F2329')
            .backgroundColor('#E4E6EA')
            .onClick(() => {
              this.twoFactorVisible = false;
              this.twoFactorInput = '';
            })
          Button('提交')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .backgroundColor('#2A5BD7')
            .onClick(() => {
              this.submitTwoFactor();
            })
        }
        .width('100%')
      }
      .width('86%')
      .padding(20)
      .backgroundColor('#FFFFFF')
      .borderRadius(14)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  confirmPanel() {
    Stack() {
      this.panelBackdrop()
      Column({ space: 12 }) {
        Text('服务器已变更')
          .fontSize(16)
          .fontColor('#1F2329')
          .width('100%')
        Text('「' + (this.confirmDevice.alias.length > 0 ? this.confirmDevice.alias : this.confirmDevice.display) +
          '」保存时使用的服务器与当前设置不同，相同的数字 ID 可能对应另一台电脑。仍然连接？')
          .fontSize(13)
          .fontColor('#5F6368')
          .width('100%')
        Row({ space: 12 }) {
          Button('取消')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .fontColor('#1F2329')
            .backgroundColor('#E4E6EA')
            .onClick(() => {
              this.confirmVisible = false;
            })
          Button('仍然连接')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .backgroundColor('#2A5BD7')
            .onClick(() => {
              this.confirmVisible = false;
              this.startConnect(this.pendingSaved !== undefined ? this.pendingSaved.value : this.targetInput, this.pendingSaved);
            })
        }
        .width('100%')
      }
      .width('86%')
      .padding(20)
      .backgroundColor('#FFFFFF')
      .borderRadius(14)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  exitPanel() {
    Stack() {
      this.panelBackdrop()
      Column({ space: 12 }) {
        Text('断开连接')
          .fontSize(16)
          .fontColor('#1F2329')
          .width('100%')
        Text(this.controller.lockOnDisconnect
          ? '断开后会被控端锁屏并返回「连接」，已保存的设备保留。'
          : '断开后会返回「连接」，已保存的设备保留。')
          .fontSize(13)
          .fontColor('#5F6368')
          .width('100%')
        Row({ space: 12 }) {
          Button('断开')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .backgroundColor('#B3261E')
              .onClick(() => {
                this.exitVisible = false;
                this.userStopped = true;
                this.stopReconnect();
                this.controller.disconnect();
              })
          Button('继续控制')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .fontColor('#1F2329')
            .backgroundColor('#E4E6EA')
            .onClick(() => {
              this.exitVisible = false;
            })
          }
          .width('100%')
          Row({ space: 12 }) {
            Button('返回桌面')
              .layoutWeight(1)
              .height(40)
              .fontSize(15)
              .fontColor('#1F2329')
              .backgroundColor('#E4E6EA')
              .onClick(() => {
                this.exitVisible = false;
                this.moveToBackground();
              })
          }
          .width('100%')
      }
      .width('86%')
      .padding(20)
      .backgroundColor('#FFFFFF')
      .borderRadius(14)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  endPanel() {
    Stack() {
      this.panelBackdrop()
      Column({ space: 12 }) {
        Text('连接已断开')
          .fontSize(16)
          .fontColor('#1F2329')
          .width('100%')
        Text(this.endMessage.length > 0 ? this.endMessage : '远端连接已结束')
          .fontSize(13)
          .fontColor('#5F6368')
          .width('100%')
        Row({ space: 12 }) {
          Button('返回')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .fontColor('#1F2329')
            .backgroundColor('#E4E6EA')
            .onClick(() => {
              this.endVisible = false;
            })
          Button('重连')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .backgroundColor('#2A5BD7')
            .onClick(() => {
              this.endVisible = false;
              this.startConnect(this.lastConnectInput);
            })
        }
        .width('100%')
      }
      .width('86%')
      .padding(20)
      .backgroundColor('#FFFFFF')
      .borderRadius(14)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  savePanel() {
    Stack() {
      this.panelBackdrop()
      Column({ space: 12 }) {
        Text('保存设备')
          .fontSize(16)
          .fontColor('#1F2329')
          .width('100%')
        if (this.saveError.length > 0) {
          Text(this.saveError)
            .fontSize(13)
            .fontColor('#B3261E')
            .width('100%')
        }
        TextInput({ placeholder: '输入别名，可留空', text: this.saveAlias })
          .height(44)
          .fontSize(15)
          .backgroundColor('#F5F6F8')
          .borderRadius(10)
          .onChange((value: string) => {
            this.saveAlias = value;
          })
          .onSubmit(() => {
            this.saveDevice();
          })
        Row({ space: 12 }) {
          Button('以后再说')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .fontColor('#1F2329')
            .backgroundColor('#E4E6EA')
            .onClick(() => {
              this.saveVisible = false;
            })
          Button('保存')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .backgroundColor('#2A5BD7')
            .onClick(() => {
              this.saveDevice();
            })
        }
        .width('100%')
      }
      .width('86%')
      .padding(20)
      .backgroundColor('#FFFFFF')
      .borderRadius(14)
    }
    .width('100%')
    .height('100%')
  }

  private handleConnect(raw: string, saved?: DeviceRecord): void {
    this.noticeText = '';
    if (saved !== undefined && this.controller.savedDeviceNeedsConfirmation(saved)) {
      this.pendingSaved = saved;
      this.confirmDevice = saved;
      this.confirmVisible = true;
      return;
    }
    this.startConnect(raw, saved);
  }

  private startConnect(raw: string, saved?: DeviceRecord): void {
    this.stopReconnect();
    this.userStopped = false;
    this.lastConnectInput = saved !== undefined ? saved.value : raw;
    this.reconnectTarget = this.lastConnectInput;
    this.reconnectSaved = saved;
    const error = this.controller.connect(raw, saved);
    this.warningText = this.controller.warning;
    if (error.length > 0) {
      this.errorText = error;
      this.needsSettings = error.startsWith('请先设置');
    }
  }

  /** Drawer "重连": drop the current session and reopen the same target, keeping it unlocked. */
  private manualReconnect(): void {
    this.stopReconnect();
    if (this.reconnectTarget.length === 0) {
      this.reconnectTarget = this.lastConnectInput;
    }
    if (this.reconnectTarget.length === 0) {
      return;
    }
    this.userStopped = false;
    if (this.phase === 'connected' || this.phase === 'connecting' || this.phase === 'authenticating') {
      this.manualReconnectPending = true;
      this.controller.disconnect(false);
      this.manualReconnectPending = false;
    }
    this.screen = 'control';
    this.startReconnect('手动重连');
  }

  /** An unexpected drop on the control page: retry the same target up to five times, then give up. */
  private startReconnect(reason: string): void {
    if (this.reconnectTarget.length === 0) {
      this.screen = 'manage';
      this.tab = 'connect';
      this.endMessage = reason;
      this.endVisible = true;
      return;
    }
    this.reconnectActive = true;
    this.reconnectAttempt = 0;
    this.noticeText = reason;
    this.scheduleReconnectAttempt(800);
  }

  private scheduleReconnectAttempt(delay: number): void {
    if (!this.reconnectActive || this.reconnectTimer !== -1) {
      return;
    }
    if (this.reconnectAttempt >= 5) {
      this.failReconnect();
      return;
    }
    this.reconnectAttempt += 1;
    this.reconnectTimer = setTimeout((): void => {
      this.reconnectTimer = -1;
      if (!this.reconnectActive) {
        return;
      }
      const error = this.controller.connect(this.reconnectTarget, this.reconnectSaved);
      if (error.length > 0 && error !== '正在连接，请稍候') {
        this.scheduleReconnectAttempt(1500);
      }
    }, delay);
  }

  private stopReconnect(): void {
    this.reconnectActive = false;
    this.reconnectAttempt = 0;
    if (this.reconnectTimer !== -1) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = -1;
    }
  }

  private failReconnect(): void {
    this.stopReconnect();
    this.screen = 'manage';
    this.tab = 'connect';
    this.endMessage = '自动重连 5 次未成功，已断开连接';
    this.endVisible = true;
  }

  private handleSaveServer(config: ServerConfigData): string {
    const error = this.controller.saveServer(config);
    this.warningText = this.controller.warning;
    if (error.length === 0) {
      this.errorText = '';
      this.needsSettings = false;
      this.noticeText = '服务器设置已保存';
    }
    return error;
  }

  /** Keep the session alive and put the whole app in the background. */
  private moveToBackground(): void {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      return;
    }
    const abilityContext = context as common.UIAbilityContext;
    abilityContext.moveAbilityToBackground().catch((): void => {
    });
  }

  private submitPassword(): void {
    const error = this.controller.submitPassword(this.passwordInput, this.rememberPassword);
    this.passwordInput = '';
    if (error.length > 0) {
      this.passwordError = error;
      return;
    }
    this.passwordError = '';
    this.passwordVisible = false;
    if (this.screen === 'manage' && this.lastConnectInput.length > 0) {
      // Password accepted: turn the phone landscape right away and wait for the session on a loading card.
      this.screen = 'control';
    }
  }

  private submitTwoFactor(): void {
    const error = this.controller.submitTwoFactor(this.twoFactorInput);
    this.twoFactorInput = '';
    if (error.length > 0) {
      this.twoFactorMessage = error;
      return;
    }
    this.twoFactorVisible = false;
    if (this.screen === 'manage' && this.lastConnectInput.length > 0) {
      this.screen = 'control';
    }
  }

  private saveDevice(): void {
    const error = this.controller.saveDevice(this.saveAlias);
    if (error.length > 0) {
      this.saveError = error;
      return;
    }
    this.saveVisible = false;
    this.saveOffer = false;
  }
}
