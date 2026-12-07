import '../models/dictionary_source.dart';
import '../models/ime_format.dart';

const _wanxiang = 'https://github.com/amzxyz/rime-wanxiang-data';
const _wanxiangTables =
    'https://raw.githubusercontent.com/amzxyz/rime-wanxiang-data/wanxiang/dicts';
const _wubi98 = 'https://github.com/yanhuacuo/98wubi-tables';

const additionalDictionarySources = [
  DictionarySource(
    id: 'wanxiang:place-names',
    title: '万象地名词库',
    publisher: '万象拼音',
    category: '地名',
    format: ImeFormat.rime,
    files: ['$_wanxiangTables/diming.dict.yaml'],
    homepage: _wanxiang,
    description: '行政区划和地名，包含拼音与权重。',
    license: 'CC BY 4.0',
  ),
  DictionarySource(
    id: 'wanxiang:people',
    title: '万象名人词库',
    publisher: '万象拼音',
    category: '人物',
    format: ImeFormat.rime,
    files: ['$_wanxiangTables/mingren.dict.yaml'],
    homepage: _wanxiang,
    description: '名人姓名、拼音和权重。',
    license: 'CC BY 4.0',
  ),
  DictionarySource(
    id: 'wanxiang:polyphonic',
    title: '万象多音字词库',
    publisher: '万象拼音',
    category: '拼音',
    format: ImeFormat.rime,
    files: ['$_wanxiangTables/duoyin.dict.yaml'],
    homepage: _wanxiang,
    description: '词语和短语的多种读音。',
    license: 'CC BY 4.0',
  ),
  DictionarySource(
    id: 'wanxiang:chemistry',
    title: '万象化学词库',
    publisher: '万象拼音',
    category: '科学',
    format: ImeFormat.rime,
    files: ['$_wanxiangTables/huaxue.dict.yaml'],
    homepage: _wanxiang,
    description: '化学术语、拼音和权重。',
    license: 'CC BY 4.0',
  ),
  DictionarySource(
    id: 'wanxiang:medicine-names',
    title: '万象药品词库',
    publisher: '万象拼音',
    category: '医学',
    format: ImeFormat.rime,
    files: ['$_wanxiangTables/yaopin.dict.yaml'],
    homepage: _wanxiang,
    description: '药品名称、拼音和权重。',
    license: 'CC BY 4.0',
  ),
  DictionarySource(
    id: 'wubi98:unicode',
    title: '五笔字型 98 · Unicode 码表',
    publisher: '98五笔资源库',
    category: '形码',
    format: ImeFormat.rime,
    files: [
      'https://raw.githubusercontent.com/yanhuacuo/98wubi-tables/master/wubi98_U.dict.yaml',
    ],
    homepage: _wubi98,
    description: '五笔 98 编码字词表，保留原始形码。',
    license: 'Unlicense',
  ),
];
