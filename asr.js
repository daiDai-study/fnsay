/**
 * ASR adapter boundary.
 *
 * The UI only consumes this small interface, so a local FunASR or
 * faster-whisper adapter can replace this implementation later.
 */
function createBrowserSpeechAdapter({ onState, onTranscript, onError }) {
  const SpeechRecognition = window.SpeechRecognition || window.webkitSpeechRecognition;
  if (!SpeechRecognition) return null;

  const recognition = new SpeechRecognition();
  recognition.continuous = true;
  recognition.interimResults = true;
  let finalText = '';

  recognition.onstart = () => onState('recording');
  recognition.onend = () => onState('idle');
  recognition.onerror = (event) => onError(event.error);
  recognition.onresult = (event) => {
    let interim = '';
    for (let i = event.resultIndex; i < event.results.length; i += 1) {
      const chunk = event.results[i][0].transcript;
      if (event.results[i].isFinal) finalText += `${chunk} `;
      else interim += chunk;
    }
    onTranscript(`${finalText}${interim}`.trim());
  };

  return {
    id: 'browser',
    setLanguage(value) { recognition.lang = value; },
    setSeed(value) { finalText = value ? `${value} ` : ''; },
    start() { recognition.start(); },
    stop() { recognition.stop(); },
  };
}
