/**
 * @name 自检源
 * @description 验证运行时契约（事件 / Promise / Buffer / 加解密 / HTTP）
 * @version 0.0.1
 * @author walkman-tv-hm
 */

const { EVENT_NAMES, on, send, utils, request } = globalThis.lx

function log(msg) {
  globalThis.__hostSync('log', String(msg), '')
}

log('bootstrap version=' + globalThis.lx.version + ' env=' + globalThis.lx.env)

// Buffer 往返
const buf = Buffer.from('你好abc', 'utf8')
log('buffer.len=' + buf.length + ' hex=' + buf.toString('hex'))
log('buffer.roundtrip=' + buf.toString('utf8'))
log('buffer.b64=' + Buffer.from('abc').toString('base64'))

// MD5 已知答案：abc -> 900150983cd24fb0d6963f7d28e17f72
log('md5(abc)=' + utils.crypto.md5('abc'))
log('random=' + utils.crypto.randomBytes(8))

on(EVENT_NAMES.request, ({ source, action, info }) => {
  if (action !== 'musicUrl') {
    return Promise.reject(new Error('unsupported action: ' + action))
  }
  const mid = info.musicInfo.songmid
  log('request source=' + source + ' type=' + info.type + ' mid=' + mid)
  return new Promise((resolve, reject) => {
    request('https://www.baidu.com/', { method: 'GET', timeout: 8000 }, (err, resp) => {
      if (err) {
        log('http err=' + (err.message || err))
        return reject(err)
      }
      log('http ok status=' + resp.statusCode + ' len=' + String(resp.body).length)
      resolve('https://example.com/' + mid + '.mp3?q=' + info.type)
    })
  })
})

send(EVENT_NAMES.inited, {
  sources: {
    kw: { name: '自检', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac'] },
  },
})
