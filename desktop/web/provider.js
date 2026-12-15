import { $, esc, t, modal, uid } from './ui.js';
import { call, native } from './store.js';

export const presets = {
  DeepSeek: ['https://api.deepseek.com', 'deepseek-flash'],
  Kimi: ['https://api.moonshot.cn/v1', 'kimi-k2.6'],
  'Kimi Global': ['https://api.moonshot.ai/v1', 'kimi-k2.6'],
  Gemini: ['https://generativelanguage.googleapis.com/v1beta/openai', 'gemini-4-hydrogen'],
  OpenAI: ['https://api.openai.com/v1', 'gpt-5.4-mini'],
  Custom: ['', ''],
};
export const vendor = (x) =>
  x === 'Custom' ? t('自定义', 'Custom') : x === 'Kimi Global' ? t('Kimi 国际版', x) : x;
export function failure(err) {
  const code = String(err?.message || err);
  return (
    {
      NO_KEY: t('请在模型设置中填写密钥。', 'Enter an API key in settings.'),
      KEYSTORE: t(
        '凭据库不可用，请尝试仅本次会话使用。',
        'Credential store unavailable. Try a session-only key.',
      ),
      BAD_KEY: t('密钥格式不正确。', 'Invalid API key.'),
      BAD_URL: t('请输入 HTTPS 接口地址，本机可用 HTTP。', 'Use HTTPS or HTTP on localhost.'),
      NETWORK: t('请检查网络和服务地址。', 'Check the endpoint and network.'),
      EMPTY: t('没有收到正文，请检查模型或流式设置。', 'No answer. Check model ID or streaming.'),
      STOPPED: t('已停止', 'Stopped'),
      'HTTP 401': t('认证失败，请检查 API Key。', 'Authentication failed. Check the key.'),
      'HTTP 429': t('已限流或额度不足。', 'Rate or quota limit reached.'),
      'HTTP 404': t('请检查接口地址和模型名称。', 'Check the URL and model ID.'),
    }[code] || code.slice(0, 155)
  );
}
export function endpoint(s) {
  let url;
  try {
    url = new URL(s.trim());
  } catch {
    throw Error('BAD_URL');
  }
  const local = ['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname);
  if (
    url.username ||
    url.password ||
    url.search ||
    url.hash ||
    !(url.protocol === 'https:' || (local && url.protocol === 'http:'))
  )
    throw Error('BAD_URL');
  url.pathname = url.pathname.replace(/\/+$/, '');
  if (!url.pathname.endsWith('/chat/completions'))
    url.pathname = url.pathname.replace(/\/+$/, '') + '/chat/completions';
  return url.href;
}
export function decoder(update) {
  const utf8 = new TextDecoder();
  let raw = '',
    answer = '',
    stream = false,
    cut = false;
  function message(obj) {
    if (obj.error) throw Error('EMPTY');
    const c = obj.choices?.[0];
    if (c?.finish_reason === 'length') cut = true;
    const value = (c?.message || c?.delta)?.content;
    if (value) answer += Array.isArray(value) ? value.map((x) => x.text || '').join('') : value;
    if (answer.length > 500000) throw Error('TOO_LARGE');
  }
  function consume(final) {
    if (!stream && /(^|\n)data:/.test(raw)) stream = true;
    if (stream) {
      const lines = raw.split(/\r?\n/);
      raw = final ? '' : lines.pop();
      for (const line of lines)
        if (line.startsWith('data:')) {
          const data = line.slice(5).trim();
          if (data && data !== '[DONE]') message(JSON.parse(data));
        }
    } else if (final) message(JSON.parse(raw));
    if (answer) update(answer);
  }
  return {
    feed(bytes) {
      raw += utf8.decode(new Uint8Array(bytes), { stream: true });
      consume(false);
    },
    finish() {
      raw += utf8.decode();
      consume(true);
      if (!answer.trim()) throw Error('EMPTY');
      return answer + (cut ? t('\n\n*已达到输出上限。*', '\n\n*Output limit reached.*') : '');
    },
  };
}
export async function send(profile, messages, job, partial = () => {}) {
  if (!native) throw Error('Desktop API required');
  const channel = new native.Channel(),
    data = decoder(partial);
  let error;
  channel.onmessage = (bytes) => {
    try {
      if (!job.cancelled) data.feed(bytes);
    } catch (e) {
      error = e;
    }
  };
  if (job.cancelled) throw Error('STOPPED');
  await call('complete', { query: { ...profile, id: job.id, messages }, channel });
  if (error) throw error;
  if (job.cancelled) throw Error('STOPPED');
  return data.finish();
}
export function settings(ai) {
  const config = ai.config;
  let probe;
  const select =
    '<select name="vendor">' +
    Object.keys(presets)
      .map(
        (x) =>
          '<option ' +
          (config.vendor === x ? 'selected' : '') +
          ' value="' +
          x +
          '">' +
          vendor(x) +
          '</option>',
      )
      .join('') +
    '</select>';
  function read(f) {
    const v = f.vendor.value,
      model = f.model.value.trim(),
      key = f.key.value.trim();
    if (!model) throw Error(t('请填写模型 ID', 'Enter a model ID'));
    const url = endpoint(v === 'Custom' ? f.url.value : presets[v][0]),
      old = config.profiles[v];
    const reuse = old?.url === url && !f.erase.checked && !key;
    const auth = key ? (f.keep.checked ? 'saved' : 'session') : reuse ? old.auth : 'none';
    if (auth === 'none' && v !== 'Custom') throw Error('NO_KEY');
    return { v, key, profile: { model, url, auth, stream: f.stream.checked } };
  }
  modal(
    t('AI 模型设置', 'AI Settings'),
    '<label>' +
      t('供应商', 'Provider') +
      select +
      '</label><label>' +
      t('接口地址', 'Base URL') +
      '<input name="url" placeholder="https://example.com/v1"></label>' +
      '<label>' +
      t('模型 ID', 'Model ID') +
      '<input name="model" required></label><label>API Key<input type="password" autocomplete="off" name="key"></label>' +
      '<label><input type="checkbox" name="stream">' +
      t('流式显示回答', 'Stream responses') +
      '</label><label><input type="checkbox" name="keep">' +
      t('新密钥保存到系统凭据库', 'Save new key to the OS credential store') +
      '</label>' +
      '<label id="erase-line"><input type="checkbox" name="erase">' +
      t('移除已保存的密钥', 'Remove the saved key') +
      '</label>' +
      '<p class="tip">' +
      t(
        '默认只在本次会话使用新密钥。问答发送所选范围与近期对话，划词翻译发送选文，全文翻译按模式发送各页图文或文字。测试会发送简短消息，可能计费。',
        'New keys last for this session by default. Chat sends the chosen scope and recent exchanges. Selection translation sends the passage. Full translation sends text and optionally page images. Testing sends a short message and may incur a charge.',
      ) +
      '</p><div class="error"></div>',
    t('保存并使用', 'Save and use'),
    async (_, f) => {
      try {
        const vendor = f.vendor.value,
          old = config.profiles[vendor];
        if (f.erase.checked && old && !f.key.value.trim()) {
          await call('set_key', { url: old.url, key: '', mode: 'forget' });
          ai.keys.delete(old.url);
          delete config.profiles[vendor];
          config.auto = false;
          await ai.save();
          ai.refresh();
          return;
        }
        const { v, key, profile } = read(f);
        if (profile.auth === 'session' && !key && !ai.keys.has(profile.url)) throw Error('NO_KEY');
        if (key) {
          const mode = profile.auth === 'saved' ? 'save' : 'session';
          if (old?.auth === 'saved' && old.url === profile.url && mode === 'session')
            await call('set_key', { url: old.url, key: '', mode: 'forget' });
          await call('set_key', { url: profile.url, key, mode });
          ai.keys.add(profile.url);
        }
        ai.cancel();
        config.profiles[v] = profile;
        config.vendor = v;
        config.auto = false;
        await ai.save();
        ai.refresh();
      } catch (e) {
        throw Error(failure(e));
      }
    },
    (f) => {
      const populate = () => {
        const v = f.vendor.value,
          old = config.profiles[v];
        f.url.value = old?.url || presets[v][0];
        f.url.readOnly = v !== 'Custom';
        f.model.value = old?.model || presets[v][1];
        f.key.value = '';
        f.keep.checked = old?.auth === 'saved';
        f.erase.checked = false;
        f.key.placeholder =
          old?.auth === 'saved'
            ? t('已保存，留空沿用', 'Leave blank to reuse key')
            : v === 'Custom'
              ? t('免密服务可留空', 'Optional for local models')
              : 'API Key';
        f.stream.checked = old?.stream ?? true;
        $('#erase-line').hidden = !old || old.auth === 'none';
        f.querySelector('.error').textContent = '';
      };
      f.vendor.onchange = populate;
      populate();
      f.querySelector('[data-test]').onclick = async (e) => {
        const b = e.currentTarget,
          out = f.querySelector('.error');
        b.disabled = true;
        out.textContent = t('正在连接…', 'Connecting…');
        try {
          const { key, profile } = read(f);
          probe = { id: uid() };
          await send(
            key ? { ...profile, auth: 'test', key } : profile,
            [{ role: 'user', content: 'Reply OK.' }],
            probe,
          );
          out.textContent = t('连接成功', 'Connected');
        } catch (err) {
          out.textContent = failure(err);
        } finally {
          b.disabled = false;
          probe = null;
        }
      };
      $('#sheet').addEventListener(
        'close',
        () => {
          if (probe) call('stop_ai', { id: probe.id }).catch(() => {});
        },
        { once: true },
      );
    },
    '<button data-test>' + t('测试连接', 'Test connection') + '</button>',
  );
}
