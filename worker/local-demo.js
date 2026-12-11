(() => {
  const { storeId, menus } = window.foodDiaryCatalog;
  const names = Object.fromEntries(Object.entries(menus).map(([name, id]) => [id, name]));
  const byId = id => document.getElementById(id);
  const format = new Intl.NumberFormat('ko-KR');
  const photos = [];
  let photoDraft;
  let visitDraft;
  let reviewDraft;

  const today = () => new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Seoul' }).format(new Date());

  async function api(path, options = {}) {
    const url = new URL(path, location.origin);
    if (url.origin !== location.origin) throw new Error('로컬 API 주소를 확인해 주세요.');
    const response = await fetch(url, {
      ...options,
      headers: { ...options.headers, Authorization: 'Bearer food-diary-demo' },
    });
    if (!response.ok) {
      const error = await response.json().catch(() => ({}));
      throw new Error(error.message ?? '로컬 API 요청에 실패했습니다.');
    }
    return response;
  }

  async function post(path, draft) {
    const response = await api(path, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'Idempotency-Key': draft.key },
      body: draft.body,
    });
    return response.json();
  }

  function draft(previous, data) {
    const body = JSON.stringify(data);
    return previous?.body === body ? previous : { body, key: crypto.randomUUID() };
  }

  async function save({ file, stars, price, notes, visibility, visit, menu }) {
    if (photoDraft?.file !== file || Date.parse(photoDraft.slot?.expiresAt) <= Date.now() && !photoDraft.ready) {
      photoDraft = {
        file,
        upload: draft(undefined, { kind: 'food', contentType: file.type, byteLength: file.size }),
      };
    }
    if (!photoDraft.ready) {
      photoDraft.slot ??= await post('/v1/uploads', photoDraft.upload);
      const slot = photoDraft.slot;
      const status = await (await api('/v1/uploads/' + slot.id)).json();
      if (status.status !== 'ready') {
        await api(slot.url, { method: 'PUT', headers: slot.headers, body: file });
        await api('/v1/uploads/' + slot.id + '/completion', { method: 'PUT' });
      }
      photoDraft.ready = true;
    }

    let visitId = visit;
    if (visit === 'new') {
      visitDraft = draft(visitDraft, { storeId, recordedDate: today(), paidKrw: price === '' ? null : Number(price) });
      visitId = (await post('/v1/visits', visitDraft)).id;
    }
    reviewDraft = draft(reviewDraft, {
      visitId, menuId: menus[menu], foodUploadId: photoDraft.slot.id, stars, visibility, body: notes,
    });
    const result = await post('/v1/reviews', reviewDraft);
    photoDraft = visitDraft = reviewDraft = undefined;
    return result;
  }

  async function renderDiary() {
    const month = today().slice(0, 7);
    const diary = await (await api('/v1/me/diary?month=' + month)).json();
    const nextPhotos = [];
    const entries = document.createDocumentFragment();
    try {
      for (const { reviews } of diary.visits) {
        for (const review of reviews) {
          const entry = document.createElement('article');
          entry.className = 'card record';
          const image = document.createElement('img');
          image.alt = names[review.menuId] + ' 음식 사진';
          image.src = URL.createObjectURL(await (await api(review.photoUrl)).blob());
          nextPhotos.push(image.src);
          const detail = document.createElement('div');
          const heading = document.createElement('h2');
          heading.textContent = names[review.menuId];
          const summary = document.createElement('p');
          summary.textContent = review.stars + ' / 5점 · ' + (review.visibility === 'public' ? '공개' : '나만 보기');
          detail.append(heading, summary);
          if (review.body) {
            const notes = document.createElement('p');
            notes.textContent = review.body;
            detail.append(notes);
          }
          entry.append(image, detail);
          entries.append(entry);
        }
      }
    } catch (error) {
      for (const photo of nextPhotos) URL.revokeObjectURL(photo);
      throw error;
    }
    for (const photo of photos.splice(0)) URL.revokeObjectURL(photo);
    photos.push(...nextPhotos);

    const empty = document.createElement('p');
    empty.id = 'empty';
    empty.textContent = '아직 저장한 기록이 없습니다.';
    empty.hidden = diary.visits.length > 0;
    byId('records').replaceChildren(empty, entries);
    byId('total').textContent = diary.totalPaidKrw === null ? '기록한 결제 금액 없음'
      : '기록한 결제 금액 ' + format.format(diary.totalPaidKrw) + '원';
    const count = diary.visits.reduce((sum, visit) => sum + visit.reviews.length, 0);
    byId('xpLine').textContent = '이번 달 방문 ' + diary.visits.length + '회 · 리뷰 ' + count + '건';

    const select = byId('visit');
    const previousVisit = select.value;
    select.replaceChildren(new Option('새 방문 · 일반 기록', 'new'));
    diary.visits.forEach(({ visit, reviews }, index) => {
      select.add(new Option(visit.recordedDate + ' 방문 ' + (index + 1) + ' · ' + names[reviews[0].menuId], visit.id));
    });
    if ([...select.options].some(option => option.value === previousVisit)) select.value = previousVisit;
    syncPrice();
  }

  function syncPrice() {
    byId('price').disabled = byId('visit').value !== 'new';
  }

  function initialize() {
    document.querySelector('header small').textContent = '로컬 Worker';
    document.querySelector('#home .hero small').textContent = '이번 달 다이어리';
    document.querySelector('#home h1').textContent = '나의 음식 기록';
    byId('xpLine').textContent = '기록 불러오는 중';
    byId('xpProgress').hidden = true;
    for (const card of document.querySelectorAll('#home > .card')) card.hidden = true;
    const month = today().slice(0, 7).split('-');
    document.querySelector('#diary .card h2').textContent = month[0] + '년 ' + Number(month[1]) + '월 기록';
    document.querySelector('label[for="price"]').textContent = '새 방문 결제액 · 선택';
    document.querySelector('#reviewForm summary').textContent = '결제액';
    for (const id of ['menuPhotos', 'receipt']) {
      document.querySelector('label[for="' + id + '"]').hidden = true;
      byId(id).hidden = true;
    }
    byId('visit').addEventListener('change', syncPrice);
    renderDiary().catch(error => { byId('xpLine').textContent = error.message; });
    document.querySelector('nav [data-target="diary"]').addEventListener('click', () => {
      renderDiary().catch(error => { byId('confirmation').textContent = error.message; });
    });
  }

  window.foodDiaryLocal = { initialize, save, renderDiary };
})();
