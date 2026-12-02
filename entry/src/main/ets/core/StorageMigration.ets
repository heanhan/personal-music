import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0001;
const TAG: string = 'StorageMigration';

/**
 * 品牌升级的一次性目录迁移：把旧版沙箱目录里的数据搬到新目录。
 *
 * 不用 moveDirSync 整目录改名（在应用沙箱路径下会报 13900020 无效参数），
 * 改为逐条目 moveFileSync（子目录递归）：目标已存在的条目跳过不覆盖，
 * 因此「新目录已先建好」或「上次迁移做了一半」都能安全续搬。
 * 失败只记日志 —— 调用方随后会自建新目录，最坏情况是旧数据留在原处，功能不受影响。
 * 老版本用户全部升级完之后，这里的旧目录名字面量可以随各 store 的调用一并删除。
 */
export function migrateLegacyDir(context: common.Context, legacyName: string, currentName: string): void {
  const legacy: string = `${context.filesDir}/${legacyName}`;
  const current: string = `${context.filesDir}/${currentName}`;
  try {
    if (!fs.accessSync(legacy)) {
      return;
    }
    if (!fs.accessSync(current)) {
      fs.mkdirSync(current);
    }
    const moved: number = moveEntries(legacy, current);
    // 搬空了就删掉旧目录；还剩东西（目标同名冲突等）就留着，下次启动再试
    if (fs.listFileSync(legacy).length === 0) {
      fs.rmdirSync(legacy);
    }
    if (moved > 0) {
      hilog.info(DOMAIN, TAG, 'migrated %{public}s -> %{public}s (%{public}d entries)', legacyName, currentName, moved);
    }
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'migrate %{public}s failed: %{public}s', legacyName, JSON.stringify(e));
  }
}

/** 逐条目搬迁，返回搬成功的条目数；同名文件跳过（新数据优先），同名目录递归合并 */
function moveEntries(srcDir: string, dstDir: string): number {
  let moved: number = 0;
  for (const name of fs.listFileSync(srcDir)) {
    const src: string = `${srcDir}/${name}`;
    const dst: string = `${dstDir}/${name}`;
    try {
      const srcIsDir: boolean = fs.statSync(src).isDirectory();
      if (fs.accessSync(dst)) {
        // 双方都是目录：递归合并（如新旧都有 lyric/ 子目录）；同名文件不覆盖
        if (srcIsDir && fs.statSync(dst).isDirectory()) {
          moved += moveEntries(src, dst);
          if (fs.listFileSync(src).length === 0) {
            fs.rmdirSync(src);
          }
        }
        continue;
      }
      if (srcIsDir) {
        fs.mkdirSync(dst);
        moveEntries(src, dst);
        if (fs.listFileSync(src).length === 0) {
          fs.rmdirSync(src);
        }
      } else {
        fs.moveFileSync(src, dst);
      }
      moved++;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'move entry %{public}s failed: %{public}s', name, JSON.stringify(e));
    }
  }
  return moved;
}