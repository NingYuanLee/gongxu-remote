import type { SideKeyId, SideKeySpec } from '../engine/SideKeys';

/** One column of side keys. Each key owns the touches that started on it until they lift. */
@Component
export struct SideKeyBar {
  @Prop keys: SideKeySpec[] = [];
  @Prop pressed: string[] = [];
  onKeyTouch: (keyId: SideKeyId, phase: string, touchId: number, inside: boolean) => void =
    (keyId: SideKeyId, phase: string, touchId: number, inside: boolean): void => {
    };
  private sizes: Map<string, number[]> = new Map<string, number[]>();

  build() {
    Column() {
      ForEach(this.keys, (spec: SideKeySpec) => {
        Stack({ alignContent: Alignment.Top }) {
          Column()
            .width(60)
            .height(44)
            .backgroundColor('#101010')
            .borderRadius(8)
            .translate({ y: 2 })
          Text(spec.id === 'ime' ? '' : spec.label)
            .width(60)
            .height(44)
            .textAlign(TextAlign.Center)
            .fontSize(spec.id === 'ime' ? 24 : (spec.kind === 'rightMode' ? 14 : (spec.kind === 'local' ? 11 : 15)))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.keyFontColor(spec))
            .linearGradient({ angle: 180, colors: this.keyGradient(spec) })
            .border({ width: 1, color: this.keyBorder(spec) })
            .borderRadius(8)
            .shadow({
              radius: this.pressed.indexOf(spec.id) >= 0 ? 2 : 4,
              color: '#00000088',
              offsetX: 0,
              offsetY: this.pressed.indexOf(spec.id) >= 0 ? 1 : 3
            })
            .translate({ y: this.pressed.indexOf(spec.id) >= 0 ? 2 : 0 })
            .onAreaChange((oldValue: Area, newValue: Area) => {
              this.sizes.set(spec.id, [newValue.width as number, newValue.height as number]);
            })
            .onTouch((event: TouchEvent) => {
              this.handleKeyTouch(spec.id, event);
            })
          if (spec.id === 'ime') {
            Stack({ alignContent: Alignment.Center }) {
              this.keyboardIcon()
            }
            .width(60)
            .height(44)
            .translate({ y: this.pressed.indexOf(spec.id) >= 0 ? 2 : 0 })
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .width(60)
        .height(48)
      }, (spec: SideKeySpec) => spec.id)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.SpaceBetween)
    .backgroundColor('#D9D9D5')
  }
  /** Flat, thick-line keyboard glyph: outline plus two key rows and a space bar. */
  @Builder
  keyboardIcon() {
    Column({ space: 3 }) {
      Row({ space: 3 }) {
        Column().width(3).height(3).backgroundColor('#FFFFFF')
        Column().width(3).height(3).backgroundColor('#FFFFFF')
        Column().width(3).height(3).backgroundColor('#FFFFFF')
        Column().width(3).height(3).backgroundColor('#FFFFFF')
      }
      Row({ space: 3 }) {
        Column().width(3).height(3).backgroundColor('#FFFFFF')
        Column().width(3).height(3).backgroundColor('#FFFFFF')
        Column().width(3).height(3).backgroundColor('#FFFFFF')
        Column().width(3).height(3).backgroundColor('#FFFFFF')
      }
      Column().width(20).height(3).backgroundColor('#FFFFFF').borderRadius(1)
    }
    .width(34)
    .height(25)
    .padding({ top: 4, bottom: 4 })
    .justifyContent(FlexAlign.Center)
    .border({ width: 2, color: '#FFFFFF' })
    .borderRadius(4)
  }

  /** Keyboard keys look like keycaps; the right-click key is an accent button, not a key. */
  private keyGradient(spec: SideKeySpec): Array<[ResourceColor, number]> {
    const down = this.pressed.indexOf(spec.id) >= 0;
    if (spec.kind === 'rightMode') {
      return down
        ? [['#2E2318', 0], ['#241B12', 1]]
        : [['#4A3A2C', 0], ['#35281D', 0.55], ['#241A12', 1]];
    }
    return down
      ? [['#2B2B2B', 0], ['#232323', 1]]
      : [['#4F4F4F', 0], ['#3D3D3D', 0.5], ['#2B2B2B', 1]];
  }

  private keyFontColor(spec: SideKeySpec): string {
    return spec.kind === 'rightMode' ? '#FFB37A' : '#F2F4F7';
  }

  private keyBorder(spec: SideKeySpec): string {
    const down = this.pressed.indexOf(spec.id) >= 0;
    if (spec.kind === 'rightMode') {
      return down ? '#B06A2E' : '#D08A45';
    }
    return down ? '#1C1C1C' : '#707070';
  }

  private handleKeyTouch(keyId: SideKeyId, event: TouchEvent): void {
    const size = this.sizes.get(keyId);
    const changed = event.changedTouches;
    for (let index = 0; index < changed.length; index++) {
      const touch = changed[index];
      let inside = true;
      if (size !== undefined) {
        inside = touch.x >= 0 && touch.x <= size[0] && touch.y >= 0 && touch.y <= size[1];
      }
      let phase = 'cancel';
      if (touch.type === TouchType.Down) {
        phase = 'down';
      } else if (touch.type === TouchType.Move) {
        phase = 'move';
      } else if (touch.type === TouchType.Up) {
        phase = 'up';
      }
      this.onKeyTouch(keyId, phase, touch.id, inside);
    }
  }
}
