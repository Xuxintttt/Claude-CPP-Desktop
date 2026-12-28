import React, { useState } from "react";
import { LoaderCircle } from "lucide-react";
import { useTranslation } from "./interface-language.mjs";
import { emptyManualDefaults } from "./proxy-setup-guide.mjs";
import { isLocalListener } from "./proxy-server.mjs";
import { SafetyMessage } from "./safety-message";
import "./initialization-ssh.css";

export function InitializationSSH({ busy, phase, onConnect, onOther, error }) {
  const tr = useTranslation();
  const [manual, setManual] = useState({ ...emptyManualDefaults, type: "ssh", name: "SSH VPS", port: "22" });
  const server = manual.server.trim();
  const serverError = isLocalListener(server)
    ? tr("这里需要节点服务器地址。本机代理端口无法用作节点。")
    : /[\s/@\\?#]|^[^:]*:[^:]*$/.test(server) ? tr("服务器地址无效，请填写 IP 地址或域名") : "";
  const validPort = /^\d+$/.test(manual.port) && Number(manual.port) > 0 && Number(manual.port) <= 65535;
  const useKey = manual.sshAuth === "private-key";
  const valid = Boolean(server && !serverError && validPort && manual.username.trim() &&
    (useKey ? manual.privateKey.includes("PRIVATE KEY") : manual.password));

  function update(event) {
    const { name, value } = event.target;
    setManual(current => name === "sshAuth"
      ? { ...current, sshAuth: value, password: "", privateKey: "", passphrase: "" }
      : { ...current, [name]: value });
  }

  function submit(event) {
    event.preventDefault();
    if (!busy && valid) onConnect({ ...manual, server, username: manual.username.trim() });
  }

  return <form className="initialization-ssh" autoComplete="off" onSubmit={submit}>
    <fieldset className="initialization-ssh-fields" disabled={busy}>
      <div className="initialization-ssh-address">
        <label>{tr("服务器地址")}
          <input name="server" dir="ltr" required spellCheck={false} autoCapitalize="none" value={manual.server}
            onChange={update} placeholder={tr("域名或 IP")} aria-invalid={Boolean(serverError)} />
        </label>
        <label>{tr("端口")}
          <input name="port" dir="ltr" type="number" min="1" max="65535" required inputMode="numeric"
            value={manual.port} onChange={update} aria-invalid={!validPort} />
        </label>
        <label>{tr("SSH 用户名")}
          <input name="username" dir="ltr" required spellCheck={false} autoCapitalize="none"
            value={manual.username} onChange={update} />
        </label>
      </div>
      {serverError && <p role="alert">{serverError}</p>}
      {!validPort && <p role="alert">{tr("节点端口应为 1–65535")}</p>}
      <div className="initialization-ssh-login">
        <fieldset className="initialization-ssh-auth">
          <legend>{tr("认证方式")}</legend>
          <div>
            <label><input type="radio" name="sshAuth" value="password" checked={!useKey} onChange={update} />{tr("密码")}</label>
            <label><input type="radio" name="sshAuth" value="private-key" checked={useKey} onChange={update} />{tr("私钥")}</label>
          </div>
        </fieldset>
        {useKey ? <label key="passphrase">{tr("私钥口令（可选）")}
          <input name="passphrase" type="password" autoComplete="new-password" value={manual.passphrase} onChange={update} />
        </label> : <label key="password">{tr("密码（必填）")}
          <input name="password" type="password" required autoComplete="new-password" value={manual.password} onChange={update} />
        </label>}
      </div>
      {useKey && <div>
        <label>{tr("私钥内容（必填）")}
          <textarea name="privateKey" dir="ltr" rows={4} required spellCheck={false} autoCapitalize="none"
            autoComplete="off" placeholder="-----BEGIN OPENSSH PRIVATE KEY-----" value={manual.privateKey}
            onChange={update} aria-describedby="initialization-ssh-private-help" />
        </label>
        <p id="initialization-ssh-private-help">{tr("粘贴完整 PEM / OpenSSH 私钥内容，不支持填写本机文件路径。")}</p>
      </div>}
      <div>
        <label>{tr("服务器公钥（可选，建议填写）")}
          <textarea name="hostKey" dir="ltr" rows={2} spellCheck={false} autoCapitalize="none"
            placeholder="ssh-ed25519 AAAA…" value={manual.hostKey} onChange={update}
            aria-describedby="initialization-ssh-host-help" />
        </label>
        <p id="initialization-ssh-host-help">{tr("留空时，连接前会请你核对服务器指纹。")}</p>
      </div>
    </fieldset>
    {error && <p role="alert"><SafetyMessage message={error} /></p>}
    <div className="initialization-ssh-actions">
      <div>
        <button type="button" className="text-button" disabled={busy} onClick={onOther}>{tr("其他代理方式")}</button>
        <span>{tr("订阅链接")} · SOCKS5 · HTTP</span>
      </div>
      <button type="submit" className="primary" disabled={busy || !valid} aria-live="polite">
        {phase && <LoaderCircle size={16} className="spin" aria-hidden="true" />}
        {phase || tr("连接并验证")}
      </button>
    </div>
  </form>;
}
