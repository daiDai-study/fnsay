const recordButton = document.querySelector('#record-button');
const recordZone = document.querySelector('#record-zone');
const recordLabel = document.querySelector('#record-label');
const transcript = document.querySelector('#transcript');
const output = document.querySelector('#output');
const transformButton = document.querySelector('#transform-button');
const useOutput = document.querySelector('#use-output');
const copyOutput = document.querySelector('#copy-output');
const wordCount = document.querySelector('#word-count');
const supportStatus = document.querySelector('#support-status');
const language = document.querySelector('#language');
let selectedMode = 'clean';
let asr;

const fillers = /(?:嗯+|呃+|啊+|那个|就是|然后呢|you know|um+|uh+|like\s+)/gi;

function updateCount() {
  wordCount.textContent = `${transcript.value.replace(/\s/g, '').length} 字`;
}

function setOutput(value) {
  output.textContent = value || '';
  if (!value) output.innerHTML = '<span class="output-placeholder">选择一种整理方式，结果会显示在这里。</span>';
  const hasOutput = Boolean(value);
  copyOutput.disabled = !hasOutput;
  useOutput.disabled = !hasOutput;
}

function normalize(text) {
  return text.replace(fillers, ' ').replace(/[，,、；;]+/g, '，').replace(/\s+/g, ' ').replace(/\s+([。！？,.!?])/g, '$1').trim();
}

function sentences(text) {
  return normalize(text).split(/(?<=[。！？.!?])\s*|\n+/).map((part) => part.trim()).filter(Boolean);
}

function transform(text, mode) {
  const clean = normalize(text);
  if (!clean) return '';
  if (mode === 'clean') return /[。！？.!?]$/.test(clean) ? clean : `${clean}。`;
  if (mode === 'concise') {
    const compact = clean.replace(/(我觉得|我认为|其实|基本上|大概|可能会|然后)/g, '').replace(/([^。！？.!?]{1,8})\1+/g, '$1');
    return /[。！？.!?]$/.test(compact) ? compact : `${compact}。`;
  }
  if (mode === 'formal') {
    const formal = clean.replace(/我想说的是|我想说/g, '现说明').replace(/你们/g, '贵方').replace(/我们/g, '我方').replace(/挺/g, '较为').replace(/要不然/g, '否则');
    return /[。！？.!?]$/.test(formal) ? formal : `${formal}。`;
  }
  return sentences(clean).map((line) => `• ${line.replace(/[。！？.!?]$/, '')}`).join('\n');
}

function setupRecognition() {
  asr = createBrowserSpeechAdapter({
    onState(state) {
      if (state === 'recording') {
        recordZone.classList.add('recording');
        recordLabel.textContent = '正在聆听…';
        recordButton.setAttribute('aria-label', '结束录音');
      } else {
        recordZone.classList.remove('recording');
        recordLabel.textContent = '点击开始说话';
        recordButton.setAttribute('aria-label', '开始录音');
      }
    },
    onTranscript(value) { transcript.value = value; updateCount(); },
    onError(error) {
      recordLabel.textContent = error === 'not-allowed' ? '麦克风权限被拒绝' : '没有听清，再试一次';
    },
  });
  if (!asr) {
    supportStatus.textContent = '当前浏览器不支持语音识别';
    recordLabel.textContent = '可直接输入文字';
    recordButton.disabled = true;
    recordButton.style.opacity = '.45';
  }
}

recordButton.addEventListener('click', () => {
  if (!asr) return;
  if (recordZone.classList.contains('recording')) asr.stop();
  else { asr.setSeed(transcript.value); asr.setLanguage(language.value); asr.start(); }
});
language.addEventListener('change', () => { if (asr) asr.setLanguage(language.value); });
transcript.addEventListener('input', updateCount);
document.querySelectorAll('.mode-button').forEach((button) => button.addEventListener('click', () => {
  document.querySelectorAll('.mode-button').forEach((item) => item.classList.remove('active'));
  button.classList.add('active'); selectedMode = button.dataset.mode;
}));
transformButton.addEventListener('click', () => setOutput(transform(transcript.value, selectedMode)));
useOutput.addEventListener('click', () => { transcript.value = output.textContent; updateCount(); });
copyOutput.addEventListener('click', async () => { await navigator.clipboard.writeText(output.textContent); copyOutput.textContent = '已复制'; setTimeout(() => { copyOutput.textContent = '复制'; }, 1200); });
document.querySelector('#clear-all').addEventListener('click', () => { transcript.value = ''; if (asr) asr.setSeed(''); setOutput(''); updateCount(); });

setupRecognition();
updateCount();
