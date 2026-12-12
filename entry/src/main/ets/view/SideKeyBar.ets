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
    Column({ space: 10 }) {
      ForEach(this.keys, (spec: SideKeySpec) => {
        Text(spec.label)
          .width(68)
          .height(54)
          .textAlign(TextAlign.Center)
          .fontSize(15)
          .fontColor(this.pressed.indexOf(spec.id) >= 0 ? '#FFFFFF' : '#E8EAED')
          .backgroundColor(this.pressed.indexOf(spec.id) >= 0 ? '#2A5BD7' : '#2E2F33')
          .borderRadius(10)
          .onAreaChange((oldValue: Area, newValue: Area) => {
            this.sizes.set(spec.id, [newValue.width as number, newValue.height as number]);
          })
          .onTouch((event: TouchEvent) => {
            this.handleKeyTouch(spec.id, event);
          })
      }, (spec: SideKeySpec) => spec.id)
    }
    .justifyContent(FlexAlign.Center)
    .height('100%')
    .padding({ left: 10, right: 10 })
    .backgroundColor('#17181B')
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
