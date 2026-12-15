/**
 * Short tactile feedback for on-screen keys and the wheel. Fails silently: a phone without a
 * vibration motor must never block input forwarding.
 */
import { vibrator } from '@kit.SensorServiceKit';

const MIN_GAP_MS = 28;

export class Haptics {
  private static lastAt: number = 0;

  static tap(duration: number): void {
    const now = Date.now();
    if (now - Haptics.lastAt < MIN_GAP_MS) {
      return;
    }
    Haptics.lastAt = now;
    try {
      vibrator.startVibration({ type: 'time', duration: duration }, { id: 0, usage: 'touch' })
        .catch((): void => {
        });
    } catch (error) {
      Haptics.lastAt = 0;
    }
  }
}
