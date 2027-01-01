import { ThemePalette } from '../model/Types';
import { settle } from './Glass';

// Positions are in item steps. Keep the fractional part until the gesture ends.
export function selectionPosition(point: number, pitch: number, gap: number, grab: number, count: number): number {
  const offset = (point - grab - (pitch - gap) / 2) / pitch;
  return Math.max(0, Math.min(count - 1, offset));
}

@Component
export struct SlidingSelection {
  @Prop selected: number;
  @Prop count: number;
  @Prop vertical: boolean = false;
  @Prop allowDrag: boolean = true;
  @Prop gap: number;
  @Prop itemHeight: number;
  @Prop radius: number;
  @Prop fill: string;
  @Prop indicatorStroke: ResourceColor;
  @BuilderParam items: () => void;
  onPreview: (index: number) => void = () => {};
  onSelect: (index: number) => void = () => {};

  @State private span: number = 0;
  @State private drag: number = -1;
  private grabOffset: number = 0;
  private pointerDown: boolean = false;
  private mouseDown: boolean = false;

  private pitch(): number {
    return this.vertical ? this.itemHeight + this.gap : (this.span + this.gap) / this.count;
  }

  private indicatorOffset(): number {
    return (this.drag < 0 ? this.selected : this.drag) * this.pitch();
  }

  private move(event: GestureEvent, start: boolean): void {
    if (!this.allowDrag || event.sourceTool === SourceTool.TOUCHPAD) { return; }
    const finger = event.fingerList[0];
    if ((!this.pointerDown && !this.mouseDown) || (!start && this.drag < 0)) { return; }
    if (!finger || (!this.vertical && this.span <= 0)) { return; }
    const point = this.vertical ? finger.localY : finger.localX;
    const pitch = this.pitch();
    if (start) {
      const down = point - (this.vertical ? event.offsetY : event.offsetX);
      const distance = down - (this.selected * pitch + (pitch - this.gap) / 2);
      // Preserve the grip when dragging the active pill from either edge.
      if (Math.abs(distance) > (pitch - this.gap) / 2) { return; }
      this.grabOffset = distance;
    }
    const next = selectionPosition(point, pitch, this.gap, this.grabOffset, this.count);
    if (Math.round(next) !== Math.round(this.drag)) { this.onPreview(Math.round(next)); }
    this.drag = next;
  }

  private finish(cancel: boolean): void {
    if (this.drag < 0) { return; }
    const target = Math.round(this.drag);
    if (!cancel && target !== this.selected) { this.onSelect(target); }
    this.onPreview(-1);
    this.drag = -1;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.vertical || this.span > 0) {
        Column()
          .width(this.vertical ? '100%' : Math.max(0, this.pitch() - this.gap))
          .height(this.itemHeight)
          .borderRadius(this.radius)
          .backgroundColor(this.fill)
          .border({ width: 1, color: this.indicatorStroke })
          .translate({ x: this.vertical ? 0 : this.indicatorOffset(), y: this.vertical ? this.indicatorOffset() : 0 })
          .scale({ x: this.drag < 0 ? 1 : 1.035, y: this.drag < 0 ? 1 : 1.045 })
          .animation(this.drag < 0 ? { duration: 320, curve: settle() } : undefined)
          .hitTestBehavior(HitTestMode.None)
      }
      this.items()
    }
    .width('100%')
    .height(this.vertical ? this.count * (this.itemHeight + this.gap) - this.gap : this.itemHeight)
    .onAreaChange((_: Area, area: Area) => { this.span = Number(area.width); })
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) { this.pointerDown = true; }
      if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) { this.pointerDown = false; }
    })
    .onMouse((ev: MouseEvent) => {
      if (ev.action === MouseAction.Press) { this.mouseDown = ev.button === MouseButton.Left; }
      if (ev.action === MouseAction.Release) { this.mouseDown = false; }
    })
    .priorityGesture(PanGesture({
      direction: !this.allowDrag ? PanDirection.None : (this.vertical ? PanDirection.Vertical : PanDirection.Horizontal),
      distance: 3
    })
      .onActionStart((event: GestureEvent) => this.move(event, true))
      .onActionUpdate((event: GestureEvent) => this.move(event, false))
      .onActionEnd(() => this.finish(false))
      .onActionCancel(() => this.finish(true)))
  }
}

// A shared, opaque track separates the options from both wallpapers and plain pages.
export class SegmentTrack implements AttributeModifier<CommonAttribute> {
  private dark: boolean;

  constructor(dark: boolean) { this.dark = dark; }

  applyNormalAttribute(view: CommonAttribute): void {
    view.backgroundColor(this.dark ? '#283342' : '#D3DEEB');
    view.border({ width: 0.8, color: this.dark ? '#506075' : '#ACBED3' });
  }
}

@Component
export struct SectionPicker {
  @Prop selected: number;
  @Prop first: string;
  @Prop second: string;
  @Prop third: string = '';
  @Prop fontSize: number;
  @Prop palette: ThemePalette;
  @State private preview: number = -1;
  onSelect: (index: number) => void = () => {};

  private active(index: number): boolean {
    return (this.preview >= 0 ? this.preview : this.selected) === index;
  }

  @Builder
  item(index: number) {
    Text(index === 0 ? this.first : (index === 1 ? this.second : this.third))
      .fontSize(this.fontSize).fontWeight(this.active(index) ? 600 : 500).maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .textAlign(TextAlign.Center)
      .fontColor(this.active(index) ? (this.palette.isDark ? '#FFFFFF' : '#095CB9') :
        (this.palette.isDark ? '#CAD6E6' : '#394B60'))
      .height(34).layoutWeight(1)
      .onClick(() => this.onSelect(index))
  }

  build() {
    Column() {
      SlidingSelection({
        selected: this.selected, count: this.third.length > 0 ? 3 : 2, gap: 2, itemHeight: 34, radius: 17,
        fill: this.palette.isDark ? '#415D7C' : '#FFFFFF',
        indicatorStroke: this.palette.isDark ? '#6588AB' : '#B9CBE2',
        onPreview: (index: number) => { this.preview = index; },
        onSelect: (index: number) => this.onSelect(index)
      }) {
        Row({ space: 2 }) {
          this.item(0)
          this.item(1)
          if (this.third.length > 0) { this.item(2) }
        }.width('100%')
      }
    }
    .width('100%').padding(2.2).borderRadius(20)
    .attributeModifier(new SegmentTrack(this.palette.isDark))
  }
}
