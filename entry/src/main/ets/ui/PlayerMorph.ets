/**
 * 一镜到底转场（迷你栏 ↔ 全屏播放页）的进度总线与弹簧驱动器
 *
 * 背景：播放页原来是 bindContentCover 全屏模态，开合只有系统那一档整页滑入滑出，
 * 迷你栏与播放页之间没有任何元素连续性。要做华为音乐那种「封面从迷你栏长成播放页」
 * 的一镜到底，前提是**播放页与迷你栏在同一棵渲染树里**（官方约束：共享几何/配对
 * 只在同树的 if/else 里成立，模态是独立渲染根，之前试过直接闪退到左上角，已撤）。
 *
 * 这套东西分三块：
 *
 * 1. **进度（K_MORPH_P）**：0 = 收起、1 = 展开，放在 AppStorage 里广播 —— 迷你栏
 *    订阅它淡出自己的封面、播放页订阅它藏起自己的封面（飞行中的封面由壳层画），
 *    与全应用 ps_* / cfg_* 的广播惯例一致。
 * 2. **矩形上报（PlayerMorphBus）**：迷你栏（可能有多个实例：HDS 那条 + 各子页面内
 *    那条）与播放页各自把封面的全局矩形（onAreaChange 的 globalPosition）报上来。
 *    id 不跨组件共用（多实例会撞），由**发起手势的那一个**在 dragStart 时带上自己
 *    量好的矩形，最准、也不用猜「现在显示的是哪条」。
 * 3. **弹簧驱动（MorphSpring）**：不用系统 animateTo 的曲线，而是 16ms 一帧的数值
 *    积分（与播放页封面那套 coverSpring 同一个模式）：阻尼比约 0.6，展开带一点过冲。
 *    好处是**可打断**——弹簧进行到一半时手指再抓住（dragStart），从当前值继续，
 *    这正是「跟手」手感的关键；animateTo 起跑后就收不回来了。
 */

/** 转场进度（0 = 收起 / 1 = 展开），AppStorage 广播 */
export const K_MORPH_P: string = 'morph_p';

/** 从手指按下到完全展开，手势要拖过的距离（vp）：拖过这段 = 进度 1。
 *  越长越「跟得住」——同样一截手指位移换来的进度越小，手感越稳。 */
export const MORPH_DRAG_VP: number = 440;

/** 一个封面的全局矩形（左上角坐标 + 边长 + 圆角半径，vp） */
export interface MorphRect {
  x: number;
  y: number;
  size: number;
  radius: number;
}

export function clamp01(v: number): number {
  return v < 0 ? 0 : (v > 1 ? 1 : v);
}

export function lerp(from: number, to: number, t: number): number {
  return from + (to - from) * t;
}

/** 缓出三次方：封面飞行的插值曲线（先快后慢，落点稳） */
export function easeOutCubic(t: number): number {
  const u: number = 1 - clamp01(t);
  return 1 - u * u * u;
}

/**
 * 手势 / 矩形的事件总线
 *
 * 发射方：MiniBarView（上滑展开）、PlayerView（下拉收起）、两者的封面 onAreaChange。
 * 接收方：壳层（pages/Index.ets）——只有它一个监听者，所以不搞监听者列表。
 * 与 DustLayer 的 dustBus 同一个模式（全局单例总线，省掉跨层级传回调）。
 */
export class PlayerMorphBus {
  private static instance: PlayerMorphBus | null = null;

  static getInstance(): PlayerMorphBus {
    if (PlayerMorphBus.instance === null) {
      PlayerMorphBus.instance = new PlayerMorphBus();
    }
    return PlayerMorphBus.instance;
  }

  /** 最近一次上报的迷你栏封面矩形（后报的赢；dragStart 带来的那个最准） */
  miniRect: MorphRect | null = null;
  /** 播放页封面的目标矩形（播放页一挂载就会报上来） */
  targetRect: MorphRect | null = null;

  /** 壳层注册的回调（begin 的参数：起点矩形，null = 下拉关闭场景，用缓存的迷你栏矩形当终点） */
  onBegin: ((fromMini: MorphRect | null) => void) | null = null;
  onUpdate: ((p: number) => void) | null = null;
  onEnd: ((open: boolean) => void) | null = null;

  reportMini(rect: MorphRect): void {
    this.miniRect = rect;
  }

  reportTarget(rect: MorphRect): void {
    this.targetRect = rect;
  }

  /** 手势开始：从迷你栏发起时带上它自己的封面矩形；下拉关闭（播放页发起）传 null */
  dragStart(fromMini: MorphRect | null): void {
    if (this.onBegin !== null) {
      this.onBegin(fromMini);
    }
  }

  /** 手势移动：p 为 0..1 的进度（展开方向），由发起方按拖动距离换算好 */
  dragUpdate(p: number): void {
    if (this.onUpdate !== null) {
      this.onUpdate(clamp01(p));
    }
  }

  /** 手势结束：open = 是否要展开到头（阈值判定由发起方做） */
  dragEnd(open: boolean): void {
    if (this.onEnd !== null) {
      this.onEnd(open);
    }
  }
}

/**
 * 弹簧进度驱动器（16ms 数值积分，模式抄 PlayerView 的 coverSpring）
 *
 * ω ≈ √65 ≈ 8.1 rad/s（约 1.0s 收住），阻尼比 ≈ 0.55（过冲约 12%，弹得清楚但不夸张）——
 * 展开时**允许过冲**：进度可以越过 1（最多到 1.15）、也可以跌破 0（最多到 -0.10），
 * 插值侧把过冲折算成封面的放大/压缩，这就是「弹」的来源。
 * 上一版把进度 clamp 在 [0,1]，弹簧的过冲全被削掉，手感就是「一下到位、没有弹性」。
 *
 * run 可以中途再来一次（比如手指抓住了飞行中的转场）：从传入的 from 继续积分。
 */
export class MorphSpring {
  private value: number = 0;
  private velocity: number = 0;
  private target: number = 0;
  private timer: number = 0;
  private lastMs: number = 0;
  private onFrame: ((v: number) => void) | null = null;
  private onEnd: ((v: number) => void) | null = null;

  /** 允许的进度范围（超出一点的余量就是过冲的空间） */
  private static clampMorph(v: number): number {
    if (v > 1.15) {
      return 1.15;
    }
    if (v < -0.10) {
      return -0.10;
    }
    return v;
  }

  /** 从 from 弹到 to：每一帧经 onFrame 发布，到位后 onEnd */
  run(from: number, to: number, frame: (v: number) => void, end: (v: number) => void): void {
    this.stop();
    this.value = MorphSpring.clampMorph(from);
    this.velocity = 0;
    this.target = to > 0.5 ? 1 : 0;
    this.onFrame = frame;
    this.onEnd = end;
    if (Math.abs(this.target - this.value) < 0.002) {
      // 已经在目标上：直接结束，不起定时器
      this.onFrame(this.target);
      this.onEnd(this.target);
      this.onFrame = null;
      this.onEnd = null;
      return;
    }
    this.lastMs = Date.now();
    this.timer = setInterval(() => {
      const now: number = Date.now();
      const dt: number = Math.min(0.05, (now - this.lastMs) / 1000);
      this.lastMs = now;
      const acc: number = (this.target - this.value) * 65 - this.velocity * 9;
      this.velocity += acc * dt;
      this.value += this.velocity * dt;
      if (Math.abs(this.target - this.value) < 0.002 && Math.abs(this.velocity) < 0.015) {
        this.value = this.target;
        this.velocity = 0;
        const end: ((v: number) => void) | null = this.onEnd;
        this.stop();
        if (this.onFrame !== null) {
          this.onFrame(this.value);
        }
        if (end !== null) {
          end(this.value);
        }
        return;
      }
      this.value = MorphSpring.clampMorph(this.value);
      if (this.onFrame !== null) {
        this.onFrame(this.value);
      }
    }, 16);
  }

  /** 停掉（不打 onEnd —— 打断场景里结束回调没意义，新一次 run 马上开始） */
  stop(): void {
    if (this.timer !== 0) {
      clearInterval(this.timer);
      this.timer = 0;
    }
    this.onFrame = null;
    this.onEnd = null;
  }
}
