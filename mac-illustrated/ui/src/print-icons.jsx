// The existing icon API keeps accessibility, sizing, ref and keyboard affordances.
// Two fields of gouache sit under a slightly irregular ink contour.
import { createLucideIcon } from "lucide-react";
export * from "lucide-react";
const paint = (d, fill, key) => ["path", { key, d, fill, stroke: "none", className: "cpp-pigment" }];
function print(name, contour, wash, ochre, details, spot = "var(--rouge,#d16543)") {
  return createLucideIcon(name, [
    ...(wash ? [paint(wash, "var(--inkfill,#8ec2c8)", "glaze")] : []),
    ...(ochre ? [paint(ochre, "var(--ochre,#f9b939)", "gold")] : []),
    ...(details ? [paint(details, spot, "spot")] : []),
    ["path", { d: contour, key: "outline", strokeWidth: "1.85", strokeLinecap: "round", strokeLinejoin: "round", fill: "none", className: "cpp-outline" }],
  ]);
}
export const UserRound = print("user-round",
  "M7.5 7.5Q7 2.8 12 2.6c5.7 0 6.7 8.8.1 9.2-2.2.1-4.5-1.5-4.6-4.3Zm-4 13.8q.8-7.6 8.7-7.5 7.4-.2 8.4 7.1M8 15l4 3.3 3.6-3.7",
  "M3 21Q5 12 12 14l1 4 3-4q4 1 5 7Z","M8 7q0-5 5-4t3 6Q11 14 8 7", "M9 15l6-1-3 4z");
export const KeyRound = print("key-round",
  "M3 21l.2-4 7.6-7.2c-2.6-8.7 10.3-10 10.4-2.2.4 4-3 6.6-7 5.6l-2.8 2.9-2.8-.2.1 2.9-2.3.1-.1 2ZM16.6 6.6l.4.5",
  "M13 3a6 6 0 0 1 6 9l-5 1-4-5Z","M2.7 20.7l.4-4.7 8.7-6.3 2.9 3.3-5 5.4L7 21Z","M16 5q3-1 2 3l-3-.3Z");
export const Archive = print("archive",
  "M2 4.2l19.7-.6.2 4-19.7.6Zm2.4 4 .4 11.4q7.2.9 14.9.1l.1-11.9M9.8 12h4.6",
  "M4 8l15.6-.3L20 20H5Z","M2.5 4.4 22 3v5L2.5 9Z","M9 11h6v3H9z");
export const Settings = print("settings",
  "M10 3q2-1 4 0l.7 2.4 2.5 1 2.2-1.1 2.1 3-1.7 2.4v2.6l1.7 2.2-2.2 3-2.2-.7-2.7 1.5-.5 2.1-3.9-.1-.7-2.4-2.4-1.2-2.4.8-1.9-3L4.3 13v-2.5L2.4 8.3l2.4-3.1 2.5 1.3 2-1.3ZM8.6 12.3c-.4-4.9 6.7-5.2 6.9-.3.3 4.2-6.2 4.7-6.9.3Z",
  "M5 5l5 .6.6-3h3.7l.5 3 5-.6 1 4-1.4 3.4 1.2 5-5.2.8-2.2 3-4-.5-.6-2.8-5.3-.6L4 10Z",
  "M9 11a3.5 3.5 0 1 1 6 2q-4 4-6-2");
export const Palette = print("palette",
  "M12 2.8c5.3-.4 10.3 3.6 9.5 9-.8 4.4-5.8.7-7.5 3.6-1.7 2.9 2 6-2.5 6C.2 21.4-.9 3.8 12 2.8ZM7 10l.1.3M11 7v.3m4.9.7.1.3M7.4 15l.1.2",
  "M4 7c5-7 18.6-4 17.1 4.7-3.3 3.7-10-1.1-8.1 8.9C5 22-1 14 4 7",
  "M4.5 10a2.3 2.3 0 1 1 4.6 0 2.3 2.3 0 1 1-4.6 0M14 8a2 2 0 1 1 4.2 0A2 2 0 1 1 14 8",
  "M9 7a2 2 0 1 1 4 0 2 2 0 1 1-4 0M5 15a2.3 2.3 0 1 1 4.6 0A2.3 2.3 0 1 1 5 15");
export const Bell = print("bell",
  "M10 4q0-3.2 3.7-1L14 4c6.1 2.3 2.8 8.7 6.7 12.4l-.5 1q-8.5.9-16.5.1l-.6-1.3C7.5 12.5 3.7 6.4 10 4Zm-.4 16q2.6 3.9 5-.2",
  "M4 16c5-3.1-.3-11 8-12q4 0 5 5L16 17Z","M12 4c2 7-1 10.7-8.5 11.7L4 18l17-.4-3.7-10Z","M9 18h6q-3 7-6 0");
export const Smartphone = print("smartphone",
  "M7 2.4l10 .1q1.6.2 1.6 2.1l-.2 14.6q0 2.8-2.2 2.5L7.4 22q-2.2 0-2.2-2.7L5 4q0-1.4 2-1.6Zm3.4 3 3-.1M11 18.5h1.7",
  "M5.7 4L18 3l.6 17.9L5 22Z","M6 12l12-5 .2 6L5 16Z","M10 17.4h4l-.7 2.6h-3Z");
export const Globe2 = print("globe-2",
  "M3 11.2C4 1.6 17-1.1 20.5 8.4 24 18.3 11.7 26.3 5 18.2q-2.5-2.7-2-7ZM12 2.8c-5.3 4.9-5 13.8-.4 18.4m.7-18.4c5.2 4.6 5.3 13.8-.2 18.4M3 12.4l18-.7",
  "M2.6 12Q5-1 16.3 4q8.9 6.6.8 15T2.6 12",
  "M4 6q5.8 3 5.5 6l-6.6.7L4 6M12 12L21 10q-2 9-9 11Z");
export const Clock3 = print("clock-3",
  "M12.3 2.5c12 .1 12.4 18 .1 19-12.7.8-13.5-18.1-.1-19ZM12 7v5l4 1.7",
  "M3.5 9C6 0 22 1 21 13q-4 12-15 6Z","M12 3q8 0 9.4 13l-10-4Z","M11 11.8q2-3 3 1l-2 1.5-1-.8Z");
export const RotateCcw = print("rotate-ccw",
  "M3.4 4v6l6.1.2M3.7 9Q9-1 17.6 5.2C28 13.1 14 29.3 5.1 17M12 7.5l.1 5 3.2 1.7",
  "M4 10Q7-1 18 5c7 6 2.2 16.1-6 16L6 17h6Q21 13 12 8l-7 3",
  "M3 4.5L10 10l-7 .3Z","M10.5 12.5l2-2.3 3.5 4Z");
export const Info = print("info",
  "M12.2 2.6c12-1 13.1 18.1.6 18.7C.7 22.6-2 3.9 12.2 2.6ZM12 7.2v.5M10.6 11.1l1.5-.1-.1 5.5m-1.5 0 3.3-.1",
  "M3 10C4 3 10-.1 17 4q8 8 0 15T3 10","M4 15Q16 13 20 6q4 11-5 15T4 15","M10.2 6a1.8 1.8 0 1 0 3.4 2q0-3-3.4-2");
export const Folder = print("folder",
  "M2.3 6q0-2.5 2.4-2l4 .1L12 7l8.5-.4q1.6 0 1.2 3.2l-.2 8.4q0 2-2 1.9L4 20.2q-2 0-2-2.5Zm.6 3.5 18.2-.4",
  "M2 5l6.5-.6L12 7h9l.6 12.3-20 .7Z","M2 9.4L22 9l-1 11H2Z");
export const FolderOpen = print("folder-open",
  "M2 19.5V5q.2-1.6 2.3-1.5l5 .2L12 7l6.2-.3q2.2-.4 2 3.4M2.4 19.5l3-8.5L22 10l-3.5 9.8z",
  "M1.8 4h7l3 3 7-.5.8 7L2 20Z","M2 20l3-9 17-.5-3.2 9.8Z");
export const Monitor = print("monitor",
  "M2.2 5.5Q2 4 3.6 3.9l16.6-.3q2-.1 1.7 2.4l-.3 9q0 1.5-1.8 1.3l-16.3.3Q2 16.7 2 15Zm5.2 15 9.5-.2m-5-3.7.1 3.4",
  "M2 4.5 21 4l.3 12.3L2 17Z","M2 12l8-4 4.2 3L21 7l1 9L3 17Z","M14 8q0-4 4-2l.5 3-3 1Z");
export const Computer = Monitor;
export const UsersRound = print("users-round",
  "M5 8a4 4 0 1 1 8-.3A4 4 0 0 1 5 8Zm-3 12q.9-6.4 7.2-6.4 6 0 6.7 6.3M16 4q6 .8 2 7M17 14q4 .6 5 5.4",
  "M2 20Q8 6 16.6 20Z","M4 7q7-8 9 2-4 7-9-2","M15 13q5 .2 7 7h-5Z");
export const Server = print("server",
  "M3 3.5l17-.1q1.3 0 1 1.5v5l-18.6.5-.2-5.5ZM3.2 14l17.6-.4.3 6.9H2.8L2.5 15ZM6.4 6.8h.6M6.4 17l.8.1m4-10.3 6.7-.2M11.2 17l6.9.1",
  "M2 4L21 3v7L2 11Z","M2 14l19-.3.2 6.5L3 21Z","M4.7 5h4v3.5H5zm0 10h4v4H5z");
export const Network = print("network",
  "M9.4 2.8h5.4l.1 5.7H9ZM3 16h5.8l-.1 5.1H3ZM15.3 16h5.5v5.4H15ZM12 9v3M6 15.5v-3l12-.2v3.3",
  "M9 2.4h6v6.4H9z","M2 15.5h7v6H2z","M15 15.6h6.5v6H15Z");
export const Blocks = print("blocks",
  "M3 3.5h7v7H3ZM14 13.7l7-.3v7.1l-7 .2zM3 14h7l-.2 7-6.8.1ZM17.6 2.6l4.1 4.1-4.4 4.5L13 7Z",
  "M3 3.5h7v7H3ZM14 14h7v7h-7z","M3 14h7v7H3Z","M17.4 2l5 5-5 5L13 7Z");
export const BookOpen = print("book-open",
  "M12 6C9 4 4.5 3 2 4L2.6 19C6 18.3 9 18.6 12 20Q16 18 21.5 19L22 4C19 3 15 4 12 6v14M5 8l4 .6M15.3 9l3.9-.8",
  "M2 4q6-1 10 2v14Q7 17 2 19Z","M12 6l9-2 1 15-10 1Z");
export const Keyboard = print("keyboard",
  "M2 5l20 .4V19L2 18.6ZM5 9h.3m3 0h.3m3 0h.3m3 0h.3m3 0h.3M5 12h.3m3 0h.3m3 0h.3m3 0h.3m3 0h.3M7 15h10",
  "M2 5h20v14H2Z","M5 14h13v2.2H5z");
export const Terminal = print("terminal","M3 5l7.5 7L3 18.7M12 19h9",
  "M2 4l10 7-9 8Z","M12 16h10v4H11Z");
export const SquareTerminal = print("square-terminal",
  "M5 3h14q2.4 0 2.4 2.2L21 19q0 2-2 2H5Q3 21 3 19L2.6 5Q3 3 5 3ZM6.6 8.2l4.1 3.8-4.1 3.7M13.4 16h4.2",
  "M3 3h18v18H3Z","M6 8l5 4-5 4Z");
export const TerminalSquare = SquareTerminal;
export const Shield = print("shield",
  "M12 2.5Q8 5.6 3.9 5.4L4 12q.7 6.3 8 9.6Q19 18.8 20 12V5.4Q15.3 5 12 2.5z",
  "M12 3l8 2-1 10-7 6Z","M12 3L4 5l1 10 7 6Z");
export const ShieldCheck = print("shield-check",
  "M12 2.5Q8 5.6 4 5.4L4 12Q5 18 12 21.6Q19 18.8 20 12V5.4Q15.3 5 12 2.5zM8.6 12l2.3 2.4 4.8-5.2",
  "M12 3l8 2-1 10-7 6-7-6L4 5Z","M12 3l7 2-1.6 2L12 5 5 7 4 5Z");
export const LockKeyhole = print("lock-keyhole",
  "M6 10h12Q20 10 20 12v7q0 2-2 2l-12-.2q-2 0-2-2L4.2 12q0-2 1.8-2ZM7.5 10V7a4.5 4.5 0 1 1 9 0v3M12 14v3",
  "M7 7q5-4 10 0v3H7Z","M4 10h16v11H4Z");
export const Star = print("star",
  "M12 2l3.1 6.5 6.9.9-5 5.1 1.1 7-6.2-3.6-6.3 3.4 1.5-7L2 9.4l6.9-.8Z",
  null,"M12 2l3.1 6.5 6.9.9-5 5.1 1.1 7-6.2-3.6-6.3 3.4 1.5-7L2 9.4l6.9-.8Z");
export const Pin = print("pin",
  "M9 3l9-.3-.7 9.1 3.4 4.1-16 .2L8 12ZM12 16v6M6 3h14",
  "M8 11h9l4 5H5Z","M9 3h9v8H8Z");
export const Trash2 = print("trash-2",
  "M3 6h18M9 6V3h6v3M5.4 6L6 20q.3 1 2 1h8q2 0 2.2-1L19 6M10 10l.2 7m4.1-7-.2 7",
  "M5 6h14l-1 15-12 .3Z","M8 3h8v3H8Z");
export const Search = print("search",
  "M17.4 10.2a7.3 7.5 0 1 1-14.6 0 7.3 7.5 0 0 1 14.6 0ZM15.7 15.9L21 21",
  "M6.4 4Q1 13 14.7 16.2Q0 21 3 7Z","M15 16l1-1 6 5-2 2Z");
export const PackageOpen = print("package-open",
  "M5 7l7-3 7 3-7 3-7-3-3 3 7 3 3-3 3 3 7-3-3-3M5 12l.3 6 6.8 3L19 18v-6M12 13v8",
  "M5 11l7 3v7l-7-3Z","M12 13l7-2v7l-7 3Z","M5 7l7-3 7 3-7 3Z");
export const Layers = print("layers",
  "M2 7l10-5 10 5-10 5ZM2 12l10 5L22 12M2 17l10 5 10-5",
  "M2 7l10-5 10 5-10 5Z","M2 11l10 3 10-3-10 6Z","M2 17l10 2 10-2-10 5Z");
export const Layers3 = Layers;
export const Puzzle = print("puzzle",
  "M4 5h5a3 3 0 1 1 6 0h4v5a3 3 0 1 1 0 6v4.4h-5a3 3 0 1 0-5.5 0H4V15a3 3 0 1 0 0-5Z",
  "M4 5h15v15h-5a3 3 0 1 0-5.5 0H4v-5a3 3 0 1 0 0-5Z","M9 5a3 3 0 1 1 6 0v4H9Z","M15 10h4a3 3 0 1 1 0 6h-4Z");
export const FileText = print("file-text",
  "M4.4 2.6h10L20 8v13H4ZM14 3v5h6M8 12h8M8 16h6",
  "M4 21V3l10-.4v6h6v12Z","M14.4 2.3L20 8h-6Z");
