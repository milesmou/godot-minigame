// Run Godot's generated WebGL shader reader against a bounded, multi-part source.
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
for (const file of process.argv.slice(2)) {
  const src = fs.readFileSync(file, 'utf8');
  const decoder = src.match(/var UTF8Decoder=.*?return str\};/s);
  const shader = src.match(/GL\.getSource=.*?return source\}/s);
  assert.ok(decoder && shader);
  const bytes = new Uint8Array(1024);
  const words = new Uint32Array(bytes.buffer);
  const parts = ['// 着色器测试 🌏\n', 'void main(){gl_Position=vec4(0.0);}'];
  parts.forEach((text, i) => {
    const data = Buffer.from(text);
    words[i] = 128 + 256 * i;
    words[2+i] = data.length;
    bytes.set(data, words[i]);
    bytes[words[i]+data.length] = 65;
  });
  for (const decoderImpl of [undefined, TextDecoder]) {
    const env = {TextDecoder:decoderImpl, HEAPU8:bytes, HEAPU32:words, GL:{}};
    vm.runInNewContext(decoder[0]+shader[0],env);
    assert.equal(env.GL.getSource(0,2,0,8), parts.join(''));
  }
  console.log('SHADER_DECODE_PASS', file);
}
