import { DeviceRecord, ServerConfigData } from '../model/Models';

/** Management page: the connect tab (default) and the settings tab. Nothing else lives here. */
@Component
export struct ManageView {
  @Prop devices: DeviceRecord[] = [];
  /** Saved device ids the kernel reports as online. */
  @Prop onlineIds: string[] = [];
  @Prop @Watch('onServerProp') server: ServerConfigData = new ServerConfigData();
  @Prop phase: string = 'idle';
  @Prop statusText: string = '';
  @Prop errorText: string = '';
  @Prop noticeText: string = '';
  @Prop warningText: string = '';
  @Prop initError: string = '';
  @Prop needsSettings: boolean = false;
  @Link targetInput: string;
  @Link tab: string;
  @State idServer: string = '';
  @State relayServer: string = '';
  @State apiServer: string = '';
  @State serverKey: string = '';
  @State settingsError: string = '';
  @State renameVisible: boolean = false;
  @State renameId: string = '';
  @State renameInput: string = '';
  onConnect: (raw: string, saved?: DeviceRecord) => void = (raw: string, saved?: DeviceRecord): void => {
  };
  onPrivacy: () => void = (): void => {};
  onCancel: () => void = (): void => {
  };
  onShowPassword: () => void = (): void => {
  };
  onSaveServer: (config: ServerConfigData) => string = (config: ServerConfigData): string => '';
  onRename: (id: string, alias: string) => void = (id: string, alias: string): void => {
  };
  onRemove: (id: string) => void = (id: string): void => {
  };

  aboutToAppear(): void {
    this.syncServerFields();
  }

  onServerProp(): void {
    this.syncServerFields();
  }

  build() {
    Stack() {
      Column() {
        Row() {
          Text('共序远控')
            .fontSize(20)
            .fontWeight(FontWeight.Medium)
            .fontColor('#1F2329')
          Blank()
          Button('隐私政策').height(36).fontSize(14).fontColor('#204FBF')
            .backgroundColor('#EBF0FB').onClick(() => { this.onPrivacy(); })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 16, bottom: 10 })

        Row({ space: 8 }) {
          this.tabButton('连接', 'connect')
          this.tabButton('设置', 'settings')
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 12 })

        if (this.tab === 'connect') {
          this.connectTab()
        } else {
          this.settingsTab()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#F5F6F8')

      if (this.renameVisible) {
        this.renamePanel()
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  tabButton(label: string, key: string) {
    Text(label)
      .fontSize(15)
      .fontColor(this.tab === key ? '#FFFFFF' : '#1F2329')
      .backgroundColor(this.tab === key ? '#2A5BD7' : '#E4E6EA')
      .borderRadius(16)
      .padding({ left: 18, right: 18, top: 7, bottom: 7 })
      .onClick(() => {
        this.tab = key;
      })
  }

  @Builder
  connectTab() {
    Scroll() {
      Column({ space: 12 }) {
        if (this.initError.length > 0) {
          Text(this.initError)
            .fontSize(13)
            .fontColor('#B3261E')
            .width('100%')
        }
        if (this.warningText.length > 0) {
          Text(this.warningText)
            .fontSize(13)
            .fontColor('#B3261E')
            .width('100%')
        }
        Text('设备 ID 或 IP 地址')
          .fontSize(13)
          .fontColor('#5F6368')
          .width('100%')
        TextInput({ placeholder: '输入设备 ID 或 IP', text: this.targetInput })
          .height(44)
          .fontSize(16)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)
          .enabled(this.phase === 'idle' || this.phase === 'failed')
          .onChange((value: string) => {
            this.targetInput = value;
          })

        if (this.phase === 'connecting' || this.phase === 'authenticating') {
          Row({ space: 10 }) {
            LoadingProgress()
              .width(22)
              .height(22)
            Text(this.statusText.length > 0 ? this.statusText : '正在连接…')
              .fontSize(14)
              .fontColor('#1F2329')
              .layoutWeight(1)
            if (this.phase === 'authenticating') {
              Text('输入密码')
                .fontSize(14)
                .fontColor('#2A5BD7')
                .padding(6)
                .onClick(() => {
                  this.onShowPassword();
                })
            }
            Text('取消')
              .fontSize(14)
              .fontColor('#B3261E')
              .padding(6)
              .onClick(() => {
                this.onCancel();
              })
          }
          .width('100%')
        } else {
          Button('连接')
            .width('100%')
            .height(44)
            .fontSize(16)
            .backgroundColor('#2A5BD7')
            .onClick(() => {
              this.onConnect(this.targetInput);
            })
        }

        if (this.errorText.length > 0) {
          Row({ space: 8 }) {
            Text(this.errorText)
              .fontSize(13)
              .fontColor('#B3261E')
              .layoutWeight(1)
            if (this.needsSettings) {
              Text('去设置')
                .fontSize(13)
                .fontColor('#2A5BD7')
                .padding(6)
                .onClick(() => {
                  this.tab = 'settings';
                })
            }
          }
          .width('100%')
        }
        if (this.noticeText.length > 0) {
          Text(this.noticeText)
            .fontSize(13)
            .fontColor('#1F7A3D')
            .width('100%')
        }

        Text('已保存的设备')
          .fontSize(13)
          .fontColor('#5F6368')
          .width('100%')
          .margin({ top: 8 })
        if (this.devices.length === 0) {
          Text('连接成功后可保存设备')
            .fontSize(14)
            .fontColor('#80868B')
            .width('100%')
            .padding({ top: 12, bottom: 12 })
        } else {
          if (this.onlineDevices().length > 0) {
            this.deviceGroupHeader('就绪', '#1F7A3D')
            ForEach(this.onlineDevices(), (device: DeviceRecord) => {
              this.deviceRow(device, true)
            }, (device: DeviceRecord) => device.id + '|' + device.alias + '|' + device.value + '|' + device.serverIdentity)
          }
          if (this.offlineDevices().length > 0) {
            this.deviceGroupHeader('未就绪（连接时需输入密码或确认服务器）', '#80868B')
            ForEach(this.offlineDevices(), (device: DeviceRecord) => {
              this.deviceRow(device, false)
            }, (device: DeviceRecord) => device.id + '|' + device.alias + '|' + device.value + '|' + device.serverIdentity)
          }
        }
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 24 })
    }
    .layoutWeight(1)
    .width('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }

  @Builder
  deviceGroupHeader(label: string, color: string) {
    Row({ space: 6 }) {
      Circle({ width: 6, height: 6 }).fill(color)
      Text(label)
        .fontSize(12)
        .fontColor(color)
    }
    .width('100%')
    .margin({ top: 6, bottom: 6 })
  }

  private onlineDevices(): DeviceRecord[] {
    return this.devices.filter((device: DeviceRecord): boolean => this.onlineIds.indexOf(device.id) >= 0);
  }

  private offlineDevices(): DeviceRecord[] {
    return this.devices.filter((device: DeviceRecord): boolean => this.onlineIds.indexOf(device.id) < 0);
  }

  @Builder
  deviceRow(device: DeviceRecord, online: boolean) {
    Row() {
      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Circle({ width: 8, height: 8 })
            .fill(online ? '#35C759' : '#B0B4B9')
          Text(device.alias.length > 0 ? device.alias : '未命名设备')
            .fontSize(16)
            .fontColor('#1F2329')
        }
        Text((device.kind === 'id' ? 'ID · ' : 'IP · ') + device.display)
          .fontSize(13)
          .fontColor('#5F6368')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(online ? '就绪' : '未就绪')
        .fontSize(12)
        .fontColor(online ? '#1F7A3D' : '#9AA0A6')
        .padding({ right: 6 })

      Text('⋯')
        .fontSize(20)
        .fontColor('#5F6368')
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .bindMenu([
          {
            value: '重命名',
            action: () => {
              this.openRename(device);
            }
          },
          {
            value: '移除',
            action: () => {
              this.onRemove(device.id);
            }
          }
        ])
    }
    .width('100%')
    .padding({ left: 14, right: 6, top: 10, bottom: 10 })
    .backgroundColor('#FFFFFF')
    .borderRadius(10)
    .margin({ bottom: 8 })
    .onClick(() => {
      this.onConnect(device.value, device);
    })
  }

  @Builder
  settingsTab() {
    Scroll() {
      Column({ space: 12 }) {
        Text('服务器设置')
          .fontSize(16)
          .fontColor('#1F2329')
          .width('100%')

        Text('ID 服务器')
          .fontSize(13)
          .fontColor('#5F6368')
          .width('100%')
        TextInput({ placeholder: '地址或域名:端口，未填端口时使用 21116', text: this.idServer })
          .height(44)
          .fontSize(15)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)
          .onChange((value: string) => {
            this.idServer = value;
          })

        Text('中继服务器')
          .fontSize(13)
          .fontColor('#5F6368')
          .width('100%')
        TextInput({ placeholder: '地址或域名:端口，未填端口时使用 21117', text: this.relayServer })
          .height(44)
          .fontSize(15)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)
          .onChange((value: string) => {
            this.relayServer = value;
          })

        Text('服务器公钥（Key）')
          .fontSize(13)
          .fontColor('#5F6368')
          .width('100%')
        TextArea({ placeholder: '粘贴公钥', text: this.serverKey })
          .height(88)
          .fontSize(14)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)
          .onChange((value: string) => {
            this.serverKey = value;
          })

        Text('API 服务器（可选）')
          .fontSize(13)
          .fontColor('#5F6368')
          .width('100%')
        TextInput({ placeholder: '可留空', text: this.apiServer })
          .height(44)
          .fontSize(15)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)
          .onChange((value: string) => {
            this.apiServer = value;
          })

        if (this.settingsError.length > 0) {
          Text(this.settingsError)
            .fontSize(13)
            .fontColor('#B3261E')
            .width('100%')
        }

        Button('保存')
          .width('100%')
          .height(44)
          .fontSize(16)
          .backgroundColor('#2A5BD7')
          .onClick(() => {
            this.saveSettings();
          })

        Text('连接参数只保存在本机；应用不预置任何公共服务器。')
          .fontSize(12)
          .fontColor('#80868B')
          .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 24 })
    }
    .layoutWeight(1)
    .width('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }

  @Builder
  renamePanel() {
    Column() {
      Column({ space: 12 }) {
        Text('重命名设备')
          .fontSize(16)
          .fontColor('#1F2329')
          .width('100%')
        TextInput({ placeholder: '输入别名', text: this.renameInput })
          .height(44)
          .fontSize(15)
          .backgroundColor('#F5F6F8')
          .borderRadius(10)
          .onChange((value: string) => {
            this.renameInput = value;
          })
        Row({ space: 12 }) {
          Button('取消')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .fontColor('#1F2329')
            .backgroundColor('#E4E6EA')
            .onClick(() => {
              this.renameVisible = false;
            })
          Button('保存')
            .layoutWeight(1)
            .height(40)
            .fontSize(15)
            .backgroundColor('#2A5BD7')
            .onClick(() => {
              this.onRename(this.renameId, this.renameInput);
              this.renameVisible = false;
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
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#66000000')
  }

  private syncServerFields(): void {
    this.idServer = this.server.idServer;
    this.relayServer = this.server.relayServer;
    this.apiServer = this.server.apiServer;
    this.serverKey = this.server.key;
  }

  private saveSettings(): void {
    const config = new ServerConfigData();
    config.idServer = this.idServer;
    config.relayServer = this.relayServer;
    config.apiServer = this.apiServer;
    config.key = this.serverKey;
    const error = this.onSaveServer(config);
    this.settingsError = error;
    if (error.length === 0) {
      this.tab = 'connect';
    }
  }

  private openRename(device: DeviceRecord): void {
    this.renameId = device.id;
    this.renameInput = device.alias;
    this.renameVisible = true;
  }
}
