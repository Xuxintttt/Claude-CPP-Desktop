import React from "react";
import { useTranslation } from "./interface-language.mjs";

export function AccountIconNumber({ number, y }) {
  const digits = String(number);
  return <text x="12" y={y} dominantBaseline="central" textAnchor="middle"
    fill="currentColor" stroke="none" fontFamily="var(--ui-font-family, system-ui, sans-serif)"
    fontSize={digits.length === 1 ? 12 : digits.length === 2 ? 10 : 8} fontWeight="700"
    {...(digits.length > 2 ? { textLength: 13, lengthAdjust: "spacingAndGlyphs" } : {})}>{digits}</text>;
}

// Keep the account number legible in conversation rows.
// The outline inherits the chrome color; the face uses the same UI font.
export function AgentIcon({ accountNumber, size = 20 }) {
  const tr = useTranslation();
  const number = Number.isInteger(accountNumber) && accountNumber > 0 ? String(accountNumber) : "";
  return <svg className="agent-icon" width={size} height={size} viewBox="0 0 24 24"
    fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round"
    role="img" aria-label={number ? tr("Agent · 账号 {0}", (number)) : "Agent"}>
    <path fill="var(--ochre)" d="M12 6C7 6 7 2 7 2c4 0 5 1 5 4Z" />
    <path fill="var(--inkfill)" d="M12 6Q12 2 18 2Q18 6 12 6Z" />
    <path d="M2 11v5m20-5v5" />
    <rect fill="var(--inkfill)" x="4" y="6" width="16" height="15" rx="4" />
    {number ? <AccountIconNumber number={number} y={14} />
      : <><path d="M8.5 11v2m7-2v2M9 16.4Q12 19 15 16.4" /></>}
  </svg>;
}
