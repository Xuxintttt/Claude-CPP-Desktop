import { manualProxyNode } from "./proxy-setup-guide.mjs";

export function preferSSH(initial, status, proxy, install) {
  return Boolean(!initial.started && !initial.prepared && !install?.pending &&
    !status?.vm_running && !status?.ready && !status?.job?.running && !status?.job?.setup_progress &&
    !proxy?.active && !proxy?.selected && Array.isArray(proxy?.sources) && !proxy.sources.length);
}

export function sameSSHRoute(proxy, verification) {
  return Boolean(verification && proxy?.selected === verification.node &&
    proxy.revision === verification.revision);
}

// The session belongs to one mounted wizard. Only remember a public key and
// identifiers for the single source we created, never a password or private key.
export async function connectSetupSSH(manual, session, { request, mutate, confirmKey, onProbe, tr }) {
  const changed = () => new Error(tr("代理配置已变化，请重新检查。"));
  const node = manualProxyNode(manual);
  if (!node["host-key"]?.length) {
    const endpoint = { server: node.server, port: node.port };
    if (session.pin?.server !== node.server || session.pin.port !== node.port) {
      const key = await request("/proxy/ssh-host-key", endpoint);
      if (!key?.host_key?.trim() || !key.fingerprint?.startsWith("SHA256:"))
        throw new Error(tr("连接失败，请重试。"));
      if (!await confirmKey(endpoint, key.fingerprint)) return null;
      session.pin = { ...endpoint, key: key.host_key };
    }
    node["host-key"] = [session.pin.key];
  }

  const before = await request("/proxy");
  const previous = session.source;
  const sources = before.sources;
  if (!Array.isArray(sources)) throw changed();
  const retry = previous && sources.length === 1 && !sources[0].remote &&
    sources[0].id === previous.id && sources[0].updated_at === previous.updated &&
    sources[0].nodes?.length === 1 && sources[0].nodes[0].id === previous.node;
  // A different window or agent may have changed the profile during confirmation.
  if (!retry && (sources.length || before.selected || before.active)) throw changed();
  const content = JSON.stringify({ proxies: [node] });
  if (retry) await mutate("refresh", { id: previous.id, content });
  else await mutate("import", { name: node.name, content, interval_hours: 0 });
  let proxy = await request("/proxy");
  const source = proxy.sources?.length === 1 && proxy.sources[0];
  const saved = source?.nodes?.length === 1 && source.nodes[0];
  if (!source?.id || source.remote || !saved?.id || saved.type !== "ssh" || saved.name !== node.name ||
      (retry && (source.id !== previous.id || saved.id !== previous.node))) throw changed();
  session.source = { id: source.id, updated: source.updated_at, node: saved.id };
  if (saved.blocked_reason) throw new Error(saved.blocked_reason);
  if (!proxy.active || !proxy.running || proxy.selected !== saved.id) {
    await mutate("select", { node_id: saved.id });
    proxy = await request("/proxy");
  }
  if (!proxy.active || !proxy.running || !proxy.revision || proxy.selected !== saved.id) throw changed();
  const route = { node: saved.id, revision: proxy.revision };
  onProbe(route);
  const settings = await request("/settings");
  const probeError = tr("未能验证 SSH 出口。请检查登录信息和服务器的 TCP 转发设置。");
  let location;
  try {
    location = await request("/settings/probe", settings);
  } catch (error) {
    throw new Error(`${probeError} ${error.message}`, { cause: error });
  }
  const current = await request("/proxy");
  if (!current.active || !current.running || !sameSSHRoute(current, route)) throw changed();
  if (!location?.ip) throw new Error(probeError);
  return { proxy: current, verification: { ...route, location } };
}
