/**
 * 内置在线音源目录。
 * 全部来自开源汇总库 xzh767/lxmusic-source-all（MIT），通过 jsDelivr CDN 拉取，国内可直连。
 * 电视上用遥控器粘贴 20KB 脚本几乎不可行，这里提供「选一条即自动下载激活」的入口。
 * 注：这些是第三方音源，接口随时可能失效；失效时换一条或改用「从链接导入」即可。
 */
export class CatalogScript {
  name: string = '';
  desc: string = '';
  url: string = '';

  constructor(name: string, desc: string, url: string) {
    this.name = name;
    this.desc = desc;
    this.url = url;
  }
}

const CDN: string = 'https://cdn.jsdelivr.net/gh/xzh767/lxmusic-source-all@main/';

export const SCRIPT_CATALOG: CatalogScript[] = [
  new CatalogScript('小熊猫 v1.1.1', '网易云 / QQ / 酷狗 / 酷我 / 咪咕',
    CDN + '%E5%B0%8F%E7%86%8A%E7%8C%ABv1.1.1.js'),
  new CatalogScript('轻量音源（多源并行）', '网易云 / QQ / 酷狗 / 酷我，多源并发取址',
    CDN + '%E8%BD%BB%E9%87%8F%E9%9F%B3%E6%BA%90_%E5%A4%9A%E6%BA%90%E5%B9%B6%E8%A1%8C%EF%BC%88%E9%85%B7%E6%88%91%E5%93%87%E7%BD%91%E6%98%93%E4%BA%91%E6%97%A0%E6%8D%9F%2B%E5%85%B6%E4%BB%96mp3%EF%BC%89.js'),
  new CatalogScript('非常刀 v5', '网易云 / QQ / 酷狗 / 酷我 / 咪咕 / 汽水',
    CDN + '%E9%9D%9E%E5%B8%B8%E5%88%80%20v5.js'),
  new CatalogScript('废材公社 内部源', '网易云 / QQ / 酷狗 / 酷我 / 咪咕',
    CDN + '%E5%BA%9F%E6%9D%90%E5%85%AC%E7%A4%BE%20%E5%86%85%E9%83%A8%E6%BA%90.js'),
  new CatalogScript('fish-music 1.9.0', '网易云 / QQ / 酷狗 / 酷我 / 咪咕',
    CDN + 'fish-music1.9.0.js'),
];
