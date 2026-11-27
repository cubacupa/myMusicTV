/*
 * lx-music 自定义源契约层。
 * 由宿主在加载用户脚本之前执行，负责提供 globalThis.lx 与 Node 风格的 Buffer。
 * 所有宿主能力（HTTP / 加解密）都通过 __hostSync 同步回到 ArkTS 侧执行。
 */
(function () {
  'use strict';

  var listeners = Object.create(null);
  var pendingHttp = Object.create(null);
  var httpSeq = 0;
  var requestSeq = 0;
  var pendingRequest = Object.create(null);

  function hostSync(op, a, b) {
    return __hostSync(op, a === undefined ? '' : String(a), b === undefined ? '' : String(b));
  }

  /* ---------------- 二进制工具 ---------------- */

  var B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

  function bytesToBase64(bytes) {
    var out = '';
    for (var i = 0; i < bytes.length; i += 3) {
      var b0 = bytes[i];
      var b1 = i + 1 < bytes.length ? bytes[i + 1] : undefined;
      var b2 = i + 2 < bytes.length ? bytes[i + 2] : undefined;
      out += B64[b0 >> 2];
      out += B64[((b0 & 3) << 4) | ((b1 === undefined ? 0 : b1) >> 4)];
      out += b1 === undefined ? '=' : B64[((b1 & 15) << 2) | ((b2 === undefined ? 0 : b2) >> 6)];
      out += b2 === undefined ? '=' : B64[b2 & 63];
    }
    return out;
  }

  function base64ToBytes(str) {
    var clean = String(str).replace(/[^A-Za-z0-9+/=]/g, '');
    var out = [];
    for (var i = 0; i < clean.length; i += 4) {
      var c0 = B64.indexOf(clean.charAt(i));
      var c1 = B64.indexOf(clean.charAt(i + 1));
      var ch2 = clean.charAt(i + 2);
      var ch3 = clean.charAt(i + 3);
      var c2 = ch2 === '=' || ch2 === '' ? -1 : B64.indexOf(ch2);
      var c3 = ch3 === '=' || ch3 === '' ? -1 : B64.indexOf(ch3);
      if (c0 < 0 || c1 < 0) {
        break;
      }
      out.push((c0 << 2) | (c1 >> 4));
      if (c2 >= 0) {
        out.push(((c1 & 15) << 4) | (c2 >> 2));
      }
      if (c3 >= 0) {
        out.push(((c2 & 3) << 6) | c3);
      }
    }
    return new Uint8Array(out);
  }

  function utf8Encode(str) {
    var out = [];
    for (var i = 0; i < str.length; i++) {
      var c = str.charCodeAt(i);
      if (c < 0x80) {
        out.push(c);
      } else if (c < 0x800) {
        out.push(0xc0 | (c >> 6), 0x80 | (c & 63));
      } else if (c >= 0xd800 && c <= 0xdbff && i + 1 < str.length) {
        var c2 = str.charCodeAt(++i);
        var cp = 0x10000 + ((c - 0xd800) << 10) + (c2 - 0xdc00);
        out.push(0xf0 | (cp >> 18), 0x80 | ((cp >> 12) & 63), 0x80 | ((cp >> 6) & 63), 0x80 | (cp & 63));
      } else {
        out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
      }
    }
    return new Uint8Array(out);
  }

  function utf8Decode(bytes) {
    var out = '';
    var i = 0;
    while (i < bytes.length) {
      var b = bytes[i++];
      if (b < 0x80) {
        out += String.fromCharCode(b);
      } else if (b < 0xe0) {
        out += String.fromCharCode(((b & 31) << 6) | (bytes[i++] & 63));
      } else if (b < 0xf0) {
        out += String.fromCharCode(((b & 15) << 12) | ((bytes[i++] & 63) << 6) | (bytes[i++] & 63));
      } else {
        var cp = ((b & 7) << 18) | ((bytes[i++] & 63) << 12) | ((bytes[i++] & 63) << 6) | (bytes[i++] & 63);
        cp -= 0x10000;
        out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 1023));
      }
    }
    return out;
  }

  function latin1Decode(bytes) {
    var out = '';
    for (var i = 0; i < bytes.length; i++) {
      out += String.fromCharCode(bytes[i]);
    }
    return out;
  }

  function hexEncode(bytes) {
    var out = '';
    for (var i = 0; i < bytes.length; i++) {
      var h = bytes[i].toString(16);
      out += h.length === 1 ? '0' + h : h;
    }
    return out;
  }

  function hexDecode(str) {
    var clean = String(str).replace(/[^0-9a-fA-F]/g, '');
    var out = [];
    for (var i = 0; i + 1 < clean.length; i += 2) {
      out.push(parseInt(clean.substr(i, 2), 16));
    }
    return new Uint8Array(out);
  }

  /* ---------------- Buffer ---------------- */

  class LxBuffer extends Uint8Array {
    static from(input, encoding) {
      if (input instanceof LxBuffer) {
        return new LxBuffer(input);
      }
      if (input instanceof Uint8Array) {
        return new LxBuffer(input);
      }
      if (typeof ArrayBuffer !== 'undefined' && input instanceof ArrayBuffer) {
        return new LxBuffer(new Uint8Array(input));
      }
      if (Array.isArray(input)) {
        return new LxBuffer(Uint8Array.from(input));
      }
      if (input && input.type === 'Buffer' && Array.isArray(input.data)) {
        return new LxBuffer(Uint8Array.from(input.data));
      }
      if (typeof input === 'number') {
        return new LxBuffer(input);
      }
      var text = input === undefined || input === null ? '' : String(input);
      var enc = encoding ? String(encoding).toLowerCase() : 'utf8';
      if (enc === 'hex') {
        return new LxBuffer(hexDecode(text));
      }
      if (enc === 'base64') {
        return new LxBuffer(base64ToBytes(text));
      }
      if (enc === 'latin1' || enc === 'binary') {
        var raw = [];
        for (var i = 0; i < text.length; i++) {
          raw.push(text.charCodeAt(i) & 0xff);
        }
        return new LxBuffer(Uint8Array.from(raw));
      }
      return new LxBuffer(utf8Encode(text));
    }

    static isBuffer(b) {
      return b instanceof LxBuffer;
    }

    static alloc(size) {
      return new LxBuffer(size);
    }

    toString(encoding, start, end) {
      var view = this;
      if (start !== undefined || end !== undefined) {
        view = this.subarray(start || 0, end === undefined ? this.length : end);
      }
      var enc = encoding ? String(encoding).toLowerCase() : 'utf8';
      if (enc === 'hex') {
        return hexEncode(view);
      }
      if (enc === 'base64') {
        return bytesToBase64(view);
      }
      if (enc === 'latin1' || enc === 'binary') {
        return latin1Decode(view);
      }
      return utf8Decode(view);
    }

    toJSON() {
      var arr = [];
      for (var i = 0; i < this.length; i++) {
        arr.push(this[i]);
      }
      return { type: 'Buffer', data: arr };
    }
  }

  /* ---------------- console 桥接 ---------------- */
  /* 脚本普遍用 console.log 打调试信息；QuickJS 默认没有 console，缺失会导致回调直接抛错。 */
  function consoleWrite(level, args) {
    var parts = [];
    for (var i = 0; i < args.length; i++) {
      var v = args[i];
      if (typeof v === 'string') {
        parts.push(v);
      } else {
        try {
          parts.push(JSON.stringify(v));
        } catch (e) {
          parts.push(String(v));
        }
      }
    }
    hostSync('log', '[' + level + '] ' + parts.join(' '), '');
  }

  globalThis.console = {
    log: function () { consoleWrite('log', arguments); },
    info: function () { consoleWrite('info', arguments); },
    warn: function () { consoleWrite('warn', arguments); },
    error: function () { consoleWrite('error', arguments); },
    debug: function () { consoleWrite('debug', arguments); },
  };

  globalThis.Buffer = LxBuffer;

  /* ---------------- 加解密（回桥到 ArkTS） ---------------- */

  function cryptoCall(kind, payload) {
    var out = hostSync('crypto', kind, payload);
    if (out.indexOf('ERR:') === 0) {
      throw new Error(out.substring(4));
    }
    return out;
  }

  /* 脚本常直接传字符串明文 / 字符串密钥（如网易 eapi），这里统一转成字节 */
  function toBytes(v) {
    if (v === undefined || v === null) {
      return new Uint8Array(0);
    }
    if (typeof v === 'string') {
      return utf8Encode(v);
    }
    if (v instanceof ArrayBuffer) {
      return new Uint8Array(v);
    }
    return v;
  }

  var cryptoUtils = {
    md5: function (input) {
      var text = typeof input === 'string' ? input : bytesToBase64(input);
      var prefix = typeof input === 'string' ? 'str:' : 'b64:';
      return cryptoCall('md5', prefix + text);
    },
    aesEncrypt: function (buffer, mode, key, iv) {
      var payload = JSON.stringify({
        m: String(mode),
        d: bytesToBase64(toBytes(buffer)),
        k: bytesToBase64(toBytes(key)),
        iv: iv ? bytesToBase64(toBytes(iv)) : '',
      });
      return LxBuffer.from(base64ToBytes(cryptoCall('aes', payload)));
    },
    rsaEncrypt: function (buffer, key) {
      var payload = JSON.stringify({
        d: bytesToBase64(toBytes(buffer)),
        k: typeof key === 'string' ? key : bytesToBase64(toBytes(key)),
      });
      return LxBuffer.from(base64ToBytes(cryptoCall('rsa', payload)));
    },
    randomBytes: function (size) {
      return cryptoCall('random', String(size || 16));
    },
  };

  /* ---------------- HTTP ---------------- */

  function request(url, options, callback) {
    var id = String(++httpSeq);
    pendingHttp[id] = callback;
    var payload = JSON.stringify({ url: String(url), options: options || {} });
    hostSync('http', id, payload);
    return function cancel() {
      if (pendingHttp[id]) {
        delete pendingHttp[id];
        hostSync('httpCancel', id, '');
      }
    };
  }

  /* ---------------- 事件 ---------------- */

  function send(eventName, datas) {
    if (eventName === 'inited') {
      var info = {
        sources: (datas && datas.sources) || {},
        openDevTools: !!(datas && datas.openDevTools),
      };
      globalThis.__lx_sources_json__ = JSON.stringify(info);
      hostSync('inited', globalThis.__lx_sources_json__, '');
      return;
    }
    if (eventName === 'updateAlert') {
      hostSync('updateAlert', JSON.stringify(datas || {}), '');
      return;
    }
    hostSync('send', String(eventName), JSON.stringify(datas === undefined ? null : datas));
  }

  function on(eventName, handler) {
    listeners[String(eventName)] = handler;
  }

  globalThis.lx = {
    version: 2,
    env: 'desktop',
    currentScriptInfo: globalThis.__lx_script_info__ || {},
    EVENT_NAMES: { request: 'request', inited: 'inited', updateAlert: 'updateAlert' },
    on: on,
    send: send,
    request: request,
    utils: {
      buffer: {
        from: function (input, encoding) {
          return LxBuffer.from(input, encoding);
        },
        bufToString: function (buf, encoding) {
          return buf && typeof buf.toString === 'function' ? buf.toString(encoding) : '';
        },
      },
      crypto: cryptoUtils,
      zlib: {
        inflate: function () {
          return Promise.reject(new Error('zlib.inflate 在当前运行时不可用'));
        },
        deflate: function () {
          return Promise.reject(new Error('zlib.deflate 在当前运行时不可用'));
        },
      },
    },
  };

  /* ---------------- 宿主 -> 脚本 的事件入口 ---------------- */

  globalThis.__lx_emit__ = function (name, a, b, c) {
    if (name === 'httpDone') {
      var cb = pendingHttp[a];
      if (cb) {
        delete pendingHttp[a];
        var err = b ? new Error(b) : null;
        // 宿主回传的是 { status, headers, body } 信封；body 与官方一致，
        // 若能解析成 JSON 则给对象（脚本普遍直接读 resp.body.xxx）。
        var env = {};
        try {
          env = JSON.parse(c || '{}');
        } catch (e0) {
          env = {};
        }
        var text = env.body === undefined || env.body === null ? '' : String(env.body);
        var data = text;
        if (text.length > 0 && (text.charAt(0) === '{' || text.charAt(0) === '[')) {
          try {
            data = JSON.parse(text);
          } catch (e1) {
            data = text;
          }
        }
        var resp = {
          statusCode: env.status || 200,
          headers: env.headers || {},
          body: data,
        };
        try {
          cb(err, resp, data);
        } catch (e) {
          // 脚本回调自身异常不影响宿主
        }
      }
      return '';
    }
    if (name === 'request') {
      var seq = a;
      var source = b;
      var rest = {};
      try {
        rest = JSON.parse(c || '{}');
      } catch (e2) {
        rest = {};
      }
      var handler = listeners['request'];
      if (!handler) {
        return 'NO_HANDLER';
      }
      var ret;
      try {
        ret = handler({ source: source, action: rest.action, info: rest.info });
      } catch (e3) {
        hostSync('requestDone', seq, JSON.stringify({ ok: false, err: String((e3 && e3.message) || e3) }));
        return '';
      }
      Promise.resolve(ret).then(function (r) {
        hostSync('requestDone', seq, JSON.stringify({ ok: true, data: r === undefined ? null : r }));
      }).catch(function (e4) {
        hostSync('requestDone', seq, JSON.stringify({ ok: false, err: String((e4 && e4.message) || e4) }));
      });
      return '';
    }
    return '';
  };

  globalThis.__lx_host_next_seq__ = function () {
    return String(++requestSeq);
  };
})();
