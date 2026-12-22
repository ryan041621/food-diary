// Called only from the optional GPS consent button.
window.captureMeal = async function () {
  const modal = document.createElement('dialog');
  modal.id = 'meal-capture';
  modal.style.cssText = 'max-width:90vw;border:none;border-radius:16px;text-align:center';
  modal.innerHTML = '<video autoplay muted playsinline style="display:block;max-width:80vw;max-height:60vh"></video>' +
    '<p aria-live="polite">카메라 연결 중…</p><button disabled>촬영</button> <button>취소</button>';
  const video = modal.querySelector('video');
  const status = modal.querySelector('p');
  const [shoot,cancel] = modal.querySelectorAll('button');
  for (const button of [shoot,cancel]) button.style.cssText='padding:12px 24px;font-size:16px';
  document.body.append(modal);
  const close = () => modal.close();
  const stop = stream => stream?.getTracks().forEach(track => track.stop());
  try {
    modal.showModal();
    window.addEventListener('pagehide',close);
    return await new Promise((resolve,reject)=>{
      modal.onclose = () => resolve(null);
      cancel.onclick = close;
      navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}},audio:false})
        .then(stream=>{
          if (!modal.open) return stop(stream);
          video.srcObject = stream;
          video.onplaying = ()=>{
            shoot.disabled=false;
            status.textContent='음식이 보이도록 촬영해 주세요.';
          };
        }).catch(reject);
      shoot.onclick = ()=>{
        try {
          shoot.disabled=true;
          const canvas=document.createElement('canvas');
          canvas.width=video.videoWidth;
          canvas.height=video.videoHeight;
          canvas.getContext('2d').drawImage(video,0,0);
          stop(video.srcObject);
          const photo=canvas.toDataURL('image/jpeg',0.92).split(',')[1];
          status.textContent='위치 확인 중…';
          const finish=(position,error=0)=>{
            const c=position?.coords;
            resolve(JSON.stringify({photo,position:c ?
              {latitude:c.latitude,longitude:c.longitude,accuracyM:c.accuracy} : {locationError:error}}));
          };
          if (!navigator.geolocation) return finish(null);
          navigator.geolocation.getCurrentPosition(finish,e=>finish(null,e.code),
            {enableHighAccuracy:true,maximumAge:0,timeout:10000});
        } catch (error) { reject(error); }
      };
    });
  } finally {
    window.removeEventListener('pagehide',close);
    stop(video.srcObject);
    close();
    modal.remove();
  }
};
