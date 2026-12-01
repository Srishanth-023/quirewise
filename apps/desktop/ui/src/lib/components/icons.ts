import arrowCounterClockwise from '@phosphor-icons/core/assets/regular/arrow-counter-clockwise.svg?raw';
import arrowLeft from '@phosphor-icons/core/assets/regular/arrow-left.svg?raw';
import arrowRight from '@phosphor-icons/core/assets/regular/arrow-right.svg?raw';
import arrowUUpLeft from '@phosphor-icons/core/assets/regular/arrow-u-up-left.svg?raw';
import arrowUUpRight from '@phosphor-icons/core/assets/regular/arrow-u-up-right.svg?raw';
import copy from '@phosphor-icons/core/assets/regular/copy.svg?raw';
import filePlus from '@phosphor-icons/core/assets/regular/file-plus.svg?raw';
import plus from '@phosphor-icons/core/assets/regular/plus.svg?raw';
import arrowClockwise from '@phosphor-icons/core/assets/regular/arrow-clockwise.svg?raw';
import arrowDown from '@phosphor-icons/core/assets/regular/arrow-down.svg?raw';
import arrowUp from '@phosphor-icons/core/assets/regular/arrow-up.svg?raw';
import command from '@phosphor-icons/core/assets/regular/command.svg?raw';
import fileArrowUp from '@phosphor-icons/core/assets/regular/file-arrow-up.svg?raw';
import fileDoc from '@phosphor-icons/core/assets/regular/file-doc.svg?raw';
import fileHtml from '@phosphor-icons/core/assets/regular/file-html.svg?raw';
import filePdf from '@phosphor-icons/core/assets/regular/file-pdf.svg?raw';
import filePpt from '@phosphor-icons/core/assets/regular/file-ppt.svg?raw';
import fileXls from '@phosphor-icons/core/assets/regular/file-xls.svg?raw';
import downloadSimple from '@phosphor-icons/core/assets/regular/download-simple.svg?raw';
import folderOpen from '@phosphor-icons/core/assets/regular/folder-open.svg?raw';
import gear from '@phosphor-icons/core/assets/regular/gear.svg?raw';
import house from '@phosphor-icons/core/assets/regular/house.svg?raw';
import image from '@phosphor-icons/core/assets/regular/image.svg?raw';
import info from '@phosphor-icons/core/assets/regular/info.svg?raw';
import keyboard from '@phosphor-icons/core/assets/regular/keyboard.svg?raw';
import lock from '@phosphor-icons/core/assets/regular/lock.svg?raw';
import magnifyingGlass from '@phosphor-icons/core/assets/regular/magnifying-glass.svg?raw';
import play from '@phosphor-icons/core/assets/regular/play.svg?raw';
import stop from '@phosphor-icons/core/assets/regular/stop.svg?raw';
import trash from '@phosphor-icons/core/assets/regular/trash.svg?raw';
import warning from '@phosphor-icons/core/assets/regular/warning.svg?raw';
import x from '@phosphor-icons/core/assets/regular/x.svg?raw';
import camera from '@phosphor-icons/core/assets/regular/camera.svg?raw';
import caretDown from '@phosphor-icons/core/assets/regular/caret-down.svg?raw';
import caretRight from '@phosphor-icons/core/assets/regular/caret-right.svg?raw';
import clockCounterClockwise from '@phosphor-icons/core/assets/regular/clock-counter-clockwise.svg?raw';
import cornersIn from '@phosphor-icons/core/assets/regular/corners-in.svg?raw';
import flowArrow from '@phosphor-icons/core/assets/regular/flow-arrow.svg?raw';
import list from '@phosphor-icons/core/assets/regular/list.svg?raw';
import scan from '@phosphor-icons/core/assets/regular/scan.svg?raw';
import scissors from '@phosphor-icons/core/assets/regular/scissors.svg?raw';
import slidersHorizontal from '@phosphor-icons/core/assets/regular/sliders-horizontal.svg?raw';

/** Phosphor Regular icons used by the app, imported one by one so unused icons are tree-shaken. */
export const icons = {
  camera,
  'caret-down': caretDown,
  'caret-right': caretRight,
  'clock-counter-clockwise': clockCounterClockwise,
  'corners-in': cornersIn,
  'flow-arrow': flowArrow,
  list,
  scan,
  scissors,
  'sliders-horizontal': slidersHorizontal,
  plus,
  'file-plus': filePlus,
  copy,
  'arrow-u-up-right': arrowUUpRight,
  'arrow-u-up-left': arrowUUpLeft,
  'arrow-right': arrowRight,
  'arrow-left': arrowLeft,
  'arrow-counter-clockwise': arrowCounterClockwise,
  'arrow-clockwise': arrowClockwise,
  'arrow-down': arrowDown,
  'arrow-up': arrowUp,
  command,
  'file-arrow-up': fileArrowUp,
  'file-pdf': filePdf,
  'file-doc': fileDoc,
  'file-ppt': filePpt,
  'file-xls': fileXls,
  'file-html': fileHtml,
  'download-simple': downloadSimple,
  'folder-open': folderOpen,
  gear,
  house,
  image,
  info,
  keyboard,
  lock,
  'magnifying-glass': magnifyingGlass,
  play,
  stop,
  trash,
  warning,
  x,
} as const;

/** Name of a bundled icon. */
export type IconName = keyof typeof icons;
