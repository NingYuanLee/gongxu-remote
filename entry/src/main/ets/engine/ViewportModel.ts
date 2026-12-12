/** Maps control-page local pixels to remote desktop pixels for the current fit, zoom and pan. */

export interface RemotePoint {
  x: number;
  y: number;
  inside: boolean;
}

export interface LocalPoint {
  x: number;
  y: number;
}

export interface Rect {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

function clamp(value: number, min: number, max: number): number {
  if (value < min) {
    return min;
  }
  if (value > max) {
    return max;
  }
  return value;
}

export class ViewportModel {
  viewW: number = 0;
  viewH: number = 0;
  remoteW: number = 0;
  remoteH: number = 0;
  /** Origin of the remote display inside the peer's desktop space (non-zero on a second monitor). */
  remoteX: number = 0;
  remoteY: number = 0;
  /** User zoom multiplier applied on top of the fit scale. */
  zoom: number = 1;
  panX: number = 0;
  panY: number = 0;
  minZoom: number = 1;
  maxZoom: number = 6;

  setViewSize(width: number, height: number): void {
    this.viewW = Math.max(width, 0);
    this.viewH = Math.max(height, 0);
    this.clampPan();
  }

  setRemoteSize(width: number, height: number, originX: number = 0, originY: number = 0): void {
    this.remoteW = Math.max(width, 0);
    this.remoteH = Math.max(height, 0);
    this.remoteX = Number.isFinite(originX) ? originX : 0;
    this.remoteY = Number.isFinite(originY) ? originY : 0;
    this.clampPan();
  }

  get ready(): boolean {
    return this.viewW > 0 && this.viewH > 0 && this.remoteW > 0 && this.remoteH > 0;
  }

  get fitScale(): number {
    if (!this.ready) {
      return 1;
    }
    return Math.min(this.viewW / this.remoteW, this.viewH / this.remoteH);
  }

  get scale(): number {
    return this.fitScale * this.zoom;
  }

  get isZoomed(): boolean {
    return this.zoom > 1.0001;
  }

  get contentRect(): Rect {
    const width = this.remoteW * this.scale;
    const height = this.remoteH * this.scale;
    const left = (this.viewW - width) / 2 + this.panX;
    const top = (this.viewH - height) / 2 + this.panY;
    return { left: left, top: top, right: left + width, bottom: top + height };
  }

  localToRemote(localX: number, localY: number): RemotePoint {
    if (!this.ready) {
      return { x: 0, y: 0, inside: false };
    }
    const rect = this.contentRect;
    const scale = this.scale;
    const inside = localX >= rect.left && localX <= rect.right && localY >= rect.top && localY <= rect.bottom;
    const x = clamp((localX - rect.left) / scale, 0, this.remoteW - 1);
    const y = clamp((localY - rect.top) / scale, 0, this.remoteH - 1);
    return { x: Math.round(this.remoteX + x), y: Math.round(this.remoteY + y), inside: inside };
  }

  remoteToLocal(remoteX: number, remoteY: number): LocalPoint {
    const rect = this.contentRect;
    const scale = this.scale;
    return { x: rect.left + (remoteX - this.remoteX) * scale, y: rect.top + (remoteY - this.remoteY) * scale };
  }

  zoomAbout(factor: number, pivotX: number, pivotY: number): void {
    if (!this.ready || !Number.isFinite(factor) || factor <= 0) {
      return;
    }
    const anchor = this.localToRemote(pivotX, pivotY);
    this.zoom = clamp(this.zoom * factor, this.minZoom, this.maxZoom);
    const scale = this.scale;
    const width = this.remoteW * scale;
    const height = this.remoteH * scale;
    const left = pivotX - (anchor.x - this.remoteX) * scale;
    const top = pivotY - (anchor.y - this.remoteY) * scale;
    this.panX = left - (this.viewW - width) / 2;
    this.panY = top - (this.viewH - height) / 2;
    this.clampPan();
  }

  panBy(dx: number, dy: number): void {
    if (!this.ready) {
      return;
    }
    this.panX += dx;
    this.panY += dy;
    this.clampPan();
  }

  resetZoom(): void {
    this.zoom = 1;
    this.panX = 0;
    this.panY = 0;
  }

  private clampPan(): void {
    if (!this.ready) {
      this.panX = 0;
      this.panY = 0;
      return;
    }
    const width = this.remoteW * this.scale;
    const height = this.remoteH * this.scale;
    const baseX = (this.viewW - width) / 2;
    const baseY = (this.viewH - height) / 2;
    if (width >= this.viewW) {
      this.panX = clamp(this.panX, baseX, -baseX);
    } else {
      this.panX = 0;
    }
    if (height >= this.viewH) {
      this.panY = clamp(this.panY, baseY, -baseY);
    } else {
      this.panY = 0;
    }
  }
}
