import React, { useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { ArrowLeft, ArrowRight, X, BookOpen } from "lucide-react";
import { useInterfaceLanguage } from "./interface-language.mjs";

// The number is a stable part of the edition. A surface and any transient
// content it opens share a palette, even when the dialog lives in a portal.
export const plates = [
  null,
  ["01-marigold", "向阳", "Sunflower", "工作环境", "油彩"],
  ["02-plum", "春信", "Plum blossom", "账户", "水墨"],
  ["03-rabbits", "追风", "Balloon ride", "通用 · 外观 · 通知", "彩铅"],
  ["04-reef", "潜航", "Reef", "网络与代理 · 远程连接", "蜡笔"],
  ["05-vine", "藤影", "Grapevine", "密码保险箱 · 授权", "剪纸"],
  ["06-roost", "归巢", "Roost", "系统与存储 · 环境与恢复", "粉彩"],
  ["07-whalecity", "鲸城", "Whale city", "工作台 · 项目与会话", "水粉"],
  ["08-sail", "启航", "Setting sail", "安装完成 · 关于", "彩墨"],
];
const sectionArt = {
  account: 2, vault: 5, "archived-sessions": 7, keyboard: 3,
  appearance: 3, notifications: 3, mobile: 4, network: 4,
  region: 4, project: 6, about: 8,
};
export const settingsPlate = id => sectionArt[id] || 3;
const surfaces = new Map();
function refreshSurface() {
  const surface = [...surfaces.values()].sort((a, b) => b.rank - a.rank)[0];
  document.documentElement.dataset.bookPlate = String(surface?.number || 1);
}
export function Chapter({ number, rank = 1 }) {
  useLayoutEffect(() => {
    const key = Symbol();
    surfaces.set(key, { number, rank });
    refreshSurface();
    return () => { surfaces.delete(key); refreshSurface(); };
  }, [number, rank]);
  return null;
}
function usePlateName(n) {
  const { active } = useInterfaceLanguage();
  const cn = active.startsWith("zh");
  const [file, name, english, section, material] = plates[n];
  return { cn, number: "0" + n, name: cn ? name : english, section, material, src: "/plates/" + file + ".webp" };
}
export function Inscription() {
  return <div className="cpp-inscription" lang="zh-CN" dir="ltr">XX专为浪漫而生</div>;
}
export function Brush({ short = false }) {
  return <svg className="cpp-brush" aria-hidden="true" width={short ? 40 : 86} height="8" viewBox="0 0 92 9">
    <path fill="currentColor" d="M.8 5.2Q11 1 51 1.4L81 .9l-2 1 12 .7-7 1 4 1Q52 3.7 8.5 8l3-1-10 1L5 6Z" />
    <path fill="currentColor" d="M21 8Q40 4 68 5L26 8.5Z"/>
  </svg>;
}
function Swatches() {
  return <span className="cpp-swatches" aria-hidden="true"><i /><i /><i /></span>;
}
function PrintMark({ number, medium = false }) {
  const plate = usePlateName(number);
  return <span dir="ltr" aria-hidden="true" className="cpp-print-mark">
    <b>{plate.number}</b><i />{plate.name}{medium && plate.cn && <small>{plate.material}</small>}<Swatches />
  </span>;
}
export function Print({ number, variant = "page", className = "" }) {
  const [open, setOpen] = useState(false);
  const art = usePlateName(number);
  const label = art.cn ? "查看插画《" + art.name + "》" : "View illustration · " + art.name;
  return <>
    <button type="button" className={"cpp-print cpp-print--" + variant + " " + className}
      onClick={() => setOpen(true)} aria-haspopup="dialog" aria-label={label} title={label}>
      <span className="cpp-print-image"><img src={art.src} alt="" draggable={false} /></span>
      {variant !== "thumb" && variant !== "strip" && <PrintMark number={number} medium={variant === "page"} />}
    </button>
    {open && <Portfolio start={number} close={() => setOpen(false)} />}
  </>;
}
export function BookButton({ number }) {
  const [open, setOpen] = useState(false);
  const { cn } = usePlateName(number);
  return <><button type="button" className="cpp-book-button" onClick={() => setOpen(true)} aria-haspopup="dialog">
    <BookOpen size={17} aria-hidden="true" />{cn ? "翻阅画册" : "Illustrations"}<Swatches /></button>
    {open && <Portfolio start={number} close={() => setOpen(false)} />}</>;
}
export function ChapterHeader({ number, title }) {
  const art = usePlateName(number);
  return <header className="cpp-chapter-header">
    <div className="cpp-heading">
      <span className="cpp-heading-count" dir="ltr"><b>{art.number}</b> <span /> {art.name}</span>
      <h3>{title}</h3>
      <Brush />
    </div>
    <Print number={number} variant="thumb" />
  </header>;
}
function Portfolio({ start, close }) {
  const [n, setN] = useState(start);
  const ref = useRef(null);
  const closer = useRef(close);
  closer.current = close;
  const art = usePlateName(n);
  const prev = () => setN(i => i === 1 ? 8 : i - 1);
  const next = () => setN(i => i === 8 ? 1 : i + 1);
  useLayoutEffect(() => {
    const dialog = ref.current;
    const previous = document.activeElement;
    dialog.showModal();
    const press = event => {
      if (event.key === "Escape") closer.current();
      else if (event.key === "ArrowLeft") prev();
      else if (event.key === "ArrowRight") next();
      else if (event.key === "Home") setN(1);
      else if (event.key === "End") setN(8);
      else return;
      event.preventDefault(); event.stopPropagation();
    };
    window.addEventListener("keydown", press, true);
    return () => {
      window.removeEventListener("keydown", press, true);
      dialog.close();
      if (previous?.isConnected) previous.focus({ preventScroll: true });
    };
  }, []);
  return createPortal(<dialog className="cpp-portfolio" ref={ref} aria-label={art.cn ? "八幅插画" : "Art portfolio"}
    onCancel={e => { e.preventDefault(); close(); }}
    onClick={e => { if (e.target === ref.current) close(); }}>
    <div className="cpp-mat" data-print={n} dir="ltr">
      <header>
        <strong>Claude C++</strong><span>0{n} / 08</span>
        <button type="button" className="icon-button" aria-label={art.cn ? "合上画册" : "Close"} onClick={close}><X size={19}/></button>
      </header>
      <div className="cpp-easel">
        <button type="button" className="icon-button" onClick={prev} aria-label={art.cn ? "上一幅" : "Previous"}><ArrowLeft size={20}/></button>
        <img key={art.src} src={art.src} alt={art.name} draggable={false} />
        <button type="button" className="icon-button" onClick={next} aria-label={art.cn ? "下一幅" : "Next"}><ArrowRight size={20}/></button>
      </div>
      <div className="cpp-caption" aria-live="polite">
        <b>{art.name}</b>{art.cn && <><span>{art.material}</span><span>{art.section}</span></>}
      </div>
      <div className="cpp-filmstrip">
        {plates.map((p,i) => p && <button key={p[0]} type="button" aria-current={i === n ? "page" : undefined}
          onClick={() => setN(i)} aria-label={art.cn ? p[1] : p[2]}><img src={"/plates/" + p[0] + ".webp"} alt="" /></button>)}
      </div>
    </div>
  </dialog>, document.getElementById("root"));
}
