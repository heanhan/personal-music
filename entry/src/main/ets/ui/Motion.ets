import { curves } from '@kit.ArkUI';

/**
 * 弹性动效语言（全应用共用的一套曲线与幅度）
 *
 * 背景：全应用原先只有零星几处动效（底栏折叠的 springMotion、回响报表的一处 springCurve、
 * 播放页封面的手写阻尼弹簧），列表行与按钮的按压没有任何反馈，自绘面板是 Friction 直上直下。
 * 这里把「弹性」收成一份可复用的语言，各交互点用同一套参数 —— 想整体调手感改这一处就行。
 *
 * 三档曲线，各管一类交互：
 *   - 按压（pressSpring）：手指按下微微缩小、抬起弹回。response 小 = 起手快；
 *     dampingFraction 略低于 1 = 回正带一点过冲，这是「弹性」感的来源。
 *   - 弹跳（popSpring）：爱心 / 播放钮这类「点一下就该跳一下」的瞬时反馈。用法是
 *     两段式：先快速放大到 SCALE_POP（短 EaseOut），再由这根弹簧拉回 1（过冲明显、收得快）。
 *   - 面板（sheetSpring）：自绘半面板从底部进场，轻微过冲后收住，比 Friction 的
 *     匀减速直上直下更有生气。
 *
 * springMotion 与 springCurve 的取舍：springMotion（response / 阻尼比）适合状态到状态的
 * 过渡，语义直白；springCurve（velocity / mass / stiffness / damping 四参数）适合要精确
 * 控制过冲量的场合（回响报表的阴影跟随就是）。这里多数用 springMotion。
 *
 * 幅度刻意收着：列表行只缩到 97.5%（全宽行缩多了会显得错位），圆钮 88%，
 * 弹跳峰值 1.3 —— 弹性是「能感觉到」，不是「看出来在动」。
 */

/** 列表行按下的缩放幅度 */
export const SCALE_ROW_PRESSED: number = 0.975;
/** 圆钮按下的缩放幅度 */
export const SCALE_BUTTON_PRESSED: number = 0.88;
/** 点按弹跳（爱心 / 播放钮）先放大到的峰值 */
export const SCALE_POP: number = 1.3;

/** 按压反馈：起手快、回正带一点过冲 */
export function pressSpring(): curves.ICurve {
  return curves.springMotion(0.3, 0.72, 0.5);
}

/** 弹跳拉回：阻尼比压低，过冲明显、快速收住 */
export function popSpring(): curves.ICurve {
  return curves.springMotion(0.32, 0.55, 0.55);
}

/** 自绘半面板进场：轻微过冲的上滑 */
export function sheetSpring(): curves.ICurve {
  return curves.springMotion(0.42, 0.8, 0.62);
}

/** 覆盖层暗底的淡入淡出时长（面板滑、暗底淡，两层各干各的，别叠同一个曲线） */
export const DIM_FADE_MS: number = 180;
