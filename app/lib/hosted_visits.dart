import 'store_visits.dart';
import 'report_queue.dart' show SanctionsPage;
import 'admin_tools.dart';
import 'store_suggestions.dart';
import 'visit_draft.dart';
import 'tab_session_stub.dart' if (dart.library.js_interop) 'tab_session_web.dart';
import 'dart:async';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'keyboard_resume.dart';
import 'viewport_stub.dart' if (dart.library.js_interop) 'viewport_web.dart';
import 'diary_navigation.dart';
import 'leave_guard.dart';
import 'registration_help.dart';
import 'signup.dart';
import 'legal_page.dart';
import 'legal_text.dart';
import 'diary_panels.dart';
import 'entry_tools.dart';
import 'activity_page.dart';
import 'diary_style.dart';
import 'welcome.dart';
import 'favorite_memory.dart' if (dart.library.js_interop) 'favorite_web.dart';
import 'won.dart';
import 'guest_search.dart';
import 'date_label.dart';
import 'naver_inline.dart';
import 'page_layout.dart';
import 'public_store.dart';
import 'diary_hub.dart';
import 'naver_search.dart';
import 'nearby.dart';
import 'naver_map.dart';
import 'withdrawal.dart';
import 'naver_frame_stub.dart'
    if (dart.library.js_interop) 'naver_frame_web.dart';
import 'public_restaurant_search.dart';
import 'public_nearby.dart';
import 'store_position.dart';
import 'store_position_stub.dart'
    if (dart.library.js_interop) 'store_position_web.dart';
import 'store_map_picker.dart';
import 'store_requests.dart';
import 'social_login.dart';
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'growth_card.dart';
import 'meal_entry.dart';
import 'expense_editor.dart';
import 'rankings.dart';
import 'public_feed.dart';
import 'store_menus.dart';
import 'visit_calendar.dart';
import 'visit_reviews.dart';

enum _VisitAction { edit, reviews }

// Tells a failed social return apart from a failure after signing in.
class SocialFailure implements Exception {
  const SocialFailure(this.cause);
  final Object cause;
}

class HostedVisits extends StatefulWidget {
  const HostedVisits({super.key, required this.api, this.social, this.onRemoteLogout, this.mapBuilder, this.restore = true, this.pickPhoto,
    this.locateQuiet = locateQuietly, this.locateAsk = locateStore});
  // UI-073: 허용된 위치만 조용히 읽는 함수와, 누를 때 권한을 묻는 함수.
  final Future<StorePosition?> Function() locateQuiet, locateAsk;
  final Future<MealPhoto?> Function()? pickPhoto;
  final bool restore;
  final VoidCallback? onRemoteLogout;
  final PickerMap? mapBuilder;
  final SocialLogin? social;
  final DiaryApi api;

  @override
  State<HostedVisits> createState() => _HostedVisitsState();
}

class _HostedVisitsState extends State<HostedVisits> {
  late final destinations = DiaryDestinations(
    access:VisitAccess(
      api:widget.api, months:historyMonths, hideCosts:()=>hideCosts,
      saved:(id)=>favorites.read().contains(id),
      favorite:(id,value)async{
        final target=favorites;
        if(target.syncing)throw StateError('sync');
        await target.change(widget.api,id,value);
        if(mounted&&signedIn)setState((){});
      },
      // A review that did not reach the server also counts as unfinished work.
      draft: () => savedId == null ? (selected?['id'] as String?) : meal.touched ? '' : null,
      prepare:prepareStore,
    ),
    available: () => mounted && signedIn && profile != null && !editing,
    open: (section) {
      if (section == null) {
        jumpToRecord();
      } else {
        openSection(section);
      }
    },
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    destinations.attach(Navigator.of(context));
  }

  List<String> historyMonths()=>[
    if(monthSummary?['month'] case final String month)month
    else koreanDate(DateTime.now()).substring(0,7),
    for(final item in previousMonths??<Json>[])if(item['month'] case final String month)month,
  ];

  void prepareStore(Json store){
    if(!mounted||!signedIn)return;
    // ‘식당 바꾸기’ leaves no selection, so what was filled moves to the new one.
    if(savedId!=null||selected!=null&&selected!['id']!=store['id']){
      amount.clear();
      recordedDate=koreanDate(DateTime.now());
      pendingStore=null;pendingDate=null;pendingAmount=null;
      restoreDraft=null;
      freshMeal();
    }
    query.clear();
    pickStore({for(final k in ['id','name','address'])k:store[k]});
    if(pageScroll.hasClients)pageScroll.jumpTo(0);
  }

  SavedStores? _favorites;
  SavedStores get favorites => _favorites??=SavedStores(profile!['id'] as String);

  Widget star(Json store) {
    final id=store['id'] as String;
    bool saved=false;
    try { saved=favorites.read().contains(id); } catch (_) {}
    return IconButton(
      tooltip:saved?'즐겨찾기 해제':'즐겨찾기 추가',
      icon:Icon(saved?Icons.star:Icons.star_border,color:saved?const Color(0xffc17a00):null),
      onPressed:busy?null:()=>run(()=>favorites.change(widget.api,id,!saved)));
  }

  void homeTop() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (pageScroll.hasClients) pageScroll.jumpTo(0);
  }

  Future<void> openSection(DiarySection section, {String? month, bool missing=false,
      bool album=false, bool unreviewed=false, int? day}) async {
    if (section==DiarySection.home) {
      homeTop();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    // Keep the three sections on a single route so switching never stacks tabs.
    var current = section;
    var visitedCalendar = section==DiarySection.calendar;
    var toTop = false;
    var toRecord = false;
    final store=await Navigator.push<Json>(context,MaterialPageRoute<Json>(
      builder:(_)=>StatefulBuilder(builder:(ctx,change) {
        final navigation=DiaryNavigation(current:current,record:(){
          if (ModalRoute.of(ctx)?.isCurrent!=true) return;
          toRecord=true;
          Navigator.pop(ctx);
        },onSelect:(next){
          if (current==next || ModalRoute.of(ctx)?.isCurrent!=true) return;
          FocusManager.instance.primaryFocus?.unfocus();
          if (next==DiarySection.home) {
            toTop=true;
            Navigator.pop(ctx);
            return;
          }
          change((){
            current=next;
            if(next==DiarySection.calendar)visitedCalendar=true;
          });
        });
        if(current==DiarySection.calendar) {
          return VisitCalendar(api:widget.api,navigation:navigation,
            initialMonth:month??koreanDate(DateTime.now()).substring(0,7),
            startWithMissing:missing,startWithAlbum:album,
            startWithUnreviewed:unreviewed,initialDay:day);
        }
        return DiaryHub(key:ValueKey(current),api:widget.api,saved:favorites,
          favorites:current==DiarySection.favorites,months:previousMonths??const [],
          navigation:navigation);
      })));
    if(!mounted)return;
    if(toTop)homeTop();
    if(toRecord)jumpToRecord();
    if(visitedCalendar)await run(loadRecent);
    if(!mounted || !signedIn)return;
    final saved=current==DiarySection.favorites;
    setState((){
      if(store!=null){
        if(!saved||savedId!=null){
          amount.clear();
          recordedDate=koreanDate(DateTime.now());
        }
        if(savedId!=null)freshMeal();
        savedId=null;
        query.text=store['name'] as String;
        selected=store;
        suggesting=false;persistVisit();
        stores=null;
        registering=false;
        message='';
      }
    });
    if(store!=null && pageScroll.hasClients){
      pageScroll.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(!mounted)return;
        if(!saved)ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content:Text("${store['name']} · 오늘 방문이면 아래 버튼으로 저장해 주세요.")));
      });
    }
  }

  final recordStart = GlobalKey();
  void jumpToRecord(){
    FocusManager.instance.primaryFocus?.unfocus();
    final target=recordStart.currentContext;
    if(target==null)return;
    // The home already opens at the search box, so show that it is ready to type.
    // Focusing cancels a running scroll, so move there at once.
    Scrollable.ensureVisible(target,alignment:0.03);
    if(!recording)searchFocus.requestFocus();
  }

  final searchFocus = FocusNode();
  MealDraft meal = MealDraft();
  // The visit whose review was saved in the same step.
  String? reviewedId;
  void freshMeal() => meal = MealDraft();
  /// A restaurant is chosen and its visit is not saved: the record screen shows.
  bool get recording => signedIn && profile != null && !editing && selected != null && savedId == null;

  void closeRecord() {
    if (busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final chosen=selected, oldMeal=meal, oldAmount=amount.text, oldDate=recordedDate;
    final lastKey=key,lastStore=pendingStore,lastDate=pendingDate,lastAmount=pendingAmount;
    final changed=meal.touched||amount.text.isNotEmpty||recordedDate!=koreanDate(DateTime.now());
    setState(() {
      restoreDraft=!changed?null:() {
        selected=chosen;meal=oldMeal;amount.text=oldAmount;recordedDate=oldDate;savedId=null;
        key=lastKey;pendingStore=lastStore;pendingDate=lastDate;pendingAmount=lastAmount;
        stores=null;registering=false;suggesting=false;message='';
        restoreDraft=null;persistVisit();
      };
      selected=null;amount.clear();query.clear();stores=null;suggesting=false;
      pendingStore=null;pendingDate=null;pendingAmount=null;
      recordedDate=koreanDate(DateTime.now());message='';
      freshMeal();persistVisit();
    });
    homeTop();
  }

  Future<void> signup()async{
    final result=await Navigator.push<String>(context,MaterialPageRoute(builder:(_)=>Signup(api:widget.api,initialEmail:email.text.trim())));
    if(!mounted||result==null)return;
    setState((){
      email.text=result;password.clear();visiblePassword=false;
      message='가입 요청을 보냈어요. 인증 메일이 도착하면 링크를 누른 뒤 로그인해 주세요. 이미 가입했다면 바로 로그인할 수 있어요.';
    });
  }

  Future<void> reviewSaved(String id)async{
    final visit=await widget.api.get('/visits/$id');
    if(!mounted||!signedIn)return;
    // Only an unsent meal is handed over; the review screen then owns it.
    final unsent=meal.touched?meal:null;
    await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>VisitReviews(api:widget.api,visit:visit,showHome:true,initial:unsent,pickPhoto:widget.pickPhoto)));
    if(!mounted||!signedIn)return;
    if(unsent!=null){freshMeal();message='';}
    await loadRecent();
  }

  final searchField = GlobalKey();
  final recentStores=<Json>[];
  bool suggesting=false;
  String? get draftAccount => profile?['id'] is String ? favorites.key : null;
  final draftStatus=ValueNotifier<bool?>(null);
  void persistVisit() {
    final account=draftAccount;
    if(account==null)return;
    final store=selected;
    final retry=pendingDate==recordedDate && pendingStore==store?['id'] &&
      pendingAmount==parsePayment(amount.text);
    final active=store!=null&&savedId==null;
    final ok=VisitDraft.write(account,active?
      VisitDraft(store,recordedDate,amount.text,retry:retry?key:null):null);
    draftStatus.value=active?ok:null;
  }

  void recoverVisit() {
    final account=draftAccount;
    if(account==null)return;
    final draft=VisitDraft.read(account);
    if(draft==null)return;
    selected=draft.store;
    recordedDate=draft.date;
    if(draft.retry case final value?){
      pendingStore=selected!['id'];
      pendingDate=recordedDate;
      pendingAmount=parsePayment(draft.amount);
      key=value;
    }
    amount.text=draft.amount;
    persistVisit();
    message='이 탭에서 작성하던 방문을 복원했어요. 내용을 확인하고 저장해 주세요.';
  }

  final pageScroll = ScrollController();
  final email = TextEditingController();
  final password = TextEditingController();
  final nickname = TextEditingController();
  final food = TextEditingController();
  final region = TextEditingController();
  Json? profile;
  bool needsConsent = false;
  final consent = GlobalKey<FormState>();
  bool editing = false;
  final amount = TextEditingController();
  final name = TextEditingController();
  final address = TextEditingController();
  StoreReference? registrationReference;
  bool _registering = false;
  bool get registering => _registering;
  set registering(bool value) {
    _registering = value;
    if (!value) registrationReference = null;
  }
  final query = TextEditingController();
  List<Json>? stores;
  Json? selected;
  String? pendingStore;
  List<Json>? recent;
  Json? monthSummary;
  List<Json>? previousMonths;
  int growthVersion = 0;
  bool hideCosts=false, compact=true;
  String recentFilter='전체', recentTerm='', recentOrder='최근순';
  String? savedId;
  VoidCallback? restoreDraft;
  final recentSearch=TextEditingController();
  bool signedIn = false;
  bool busy = false;
  bool confirmingVisit = false;
  String message = '';
  String key = requestKey();
  String recordedDate = koreanDate(DateTime.now());
  String? pendingDate;
  int? pendingAmount;

  StreamSubscription<bool>? keyboardResume;

  @override
  void dispose() {
    LeaveGuard.remove(this);
    tabs.dispose();
    draftStatus.dispose();
    keyboardResume?.cancel();
    for (final controller in [recentSearch, email, password, nickname, food, region, amount, query, name, address]) {
      controller.dispose();
    }
    meal.dispose();
    searchFocus.dispose();
    destinations.detach();
    pageScroll.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() { busy = true; message = ''; });
    try {
      await action();
    } on ApiFailure catch (error) {
      if (!mounted) return;
      message = error.message;
      if (error.status == 401) logout(notify: false);
    } catch (_) {
      if (mounted) message = '연결을 확인하고 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String loginEmail = "";
  static const emailKey = 'food-diary.login-email';
  static const keepKey = 'food-diary.keep-login';
  bool rememberEmail = false;
  // The stored login is being checked, or could not be checked yet.
  bool restoring = false;
  bool visiblePassword = false;

  void saveEmail(String? value) {
    try {
      writeSaved(emailKey, value);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('이메일 저장 설정을 변경하지 못했어요. 브라우저 저장소를 확인해 주세요.')));
    }
  }

  void saveKeepLogin(bool value) {
    setState(() => widget.api.keepLogin = value);
    try {
      writeSaved(keepKey, value ? null : 'off');
    } catch (_) {
      // The choice still applies to the next login on this screen.
    }
  }

  late final TabSession tabs;
  final endedDuringLogin = <String>{};

  void endFromOtherTab(String account) {
    if (!mounted) return;
    // Another account may be active while this tab still holds an old draft.
    if (account != draftAccount) {
      VisitDraft.write(account, null);
      if (busy && profile == null) endedDuringLogin.add(account);
      return;
    }
    tabs.closeCapture();
    setState(() => logout(notify: false));
    widget.onRemoteLogout?.call();
  }

  void logout({bool notify = true}) {
    if (draftAccount case final account?) {
      VisitDraft.write(account, null);
      if (notify) tabs.notify(account);
    }
    draftStatus.value=null;
    suggesting=false;recentStores.clear();
    savedId=null;restoreDraft=null;recentSearch.clear();recentTerm='';recentOrder='최근순';
    freshMeal(); reviewedId=null;
    hideCosts=false; compact=true; recentFilter="전체";
    loginEmail = "";
    visiblePassword = false;
    password.clear();
    if (!rememberEmail) email.clear();
    widget.social?.discardCallback();
    // Without notify the login already ended here or in the tab that sent it.
    widget.api.signOut(revoke: notify);
    restoring = false;
    signedIn = false;
    nickname.clear();
    food.clear();
    region.clear();
    profile = null;
    needsConsent = false;
    _favorites=null;
    editing = false;
    query.clear();
    registering = false;
    name.clear();
    address.clear();
    selected = null;
    stores = null;
    pendingStore = null;
    recent = null;
    monthSummary = null;
    previousMonths = null;
    amount.clear();
    key = requestKey();
    pendingDate = null;
    pendingAmount = null;
  }

  @override
  void initState() {
    super.initState();
    tabs = TabSession(endFromOtherTab);
    LeaveGuard.add(this, () => signedIn && (registering && !editing || editing ||
        meal.touched || savedId == null && (selected != null || amount.text.isNotEmpty)));
    amount.addListener(persistVisit);
    if (kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      keyboardResume = watchKeyboardResume(pageHidden, () {
        if (mounted) refreshViewport();
      });
    }
    try {
      email.text = readSaved(emailKey) ?? '';
      rememberEmail = email.text.isNotEmpty;
    } catch (_) {}
    if (sharedStoreId(Uri.base) case final String id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openPublicStore(context, widget.api, id);
      });
    }
    try {
      widget.api.keepLogin = readSaved(keepKey) != 'off';
    } catch (_) {}
    restoring = widget.restore && widget.api.hasSavedLogin;
    if (widget.social != null || restoring) run(openSession);
  }

  // A returning social login comes first. If it was cancelled or failed, the
  // login that was already on this device continues.
  Future<void> openSession() async {
    Object? failure;
    if (widget.social != null) {
      try {
        if (await initializeSocial()) return;
      } on SocialFailure catch (error) {
        failure = error.cause;
      }
    }
    if (!mounted) return;
    if (restoring) {
      if (await widget.api.restore()) {
        if (!mounted) return;
        restoring = false;
        loginEmail = widget.api.passwordEmail ?? '';
        await finishLogin();
        return;
      }
      restoring = false;
    }
    if (failure != null) throw failure;
  }

  Future<bool> initializeSocial() async {
    final social = widget.social!;
    final bool returned;
    try {
      returned = await social.initialize(widget.api);
    } catch (error) {
      throw SocialFailure(error);
    }
    if (!returned || !mounted) return false;
    restoring = false;
    loginEmail = widget.api.passwordEmail ?? '';
    if (social.withdrawalChallenge case final String token) {
      // The OAuth return starts a new page. Identify the account before
      // confirmation, without restoring the draft until the user cancels.
      if (!await readProfile()) return true;
      if (await withdraw(challenge: token)) return true;
      if (!mounted) return true;
      signedIn = true;
      await showProfile();
      return true;
    }
    await finishLogin();
    return true;
  }

  Future<bool> withdraw({String? challenge}) async {
    final done = await Navigator.push<bool>(context, MaterialPageRoute<bool>(
      builder: (_) => Withdrawal(api: widget.api, email: loginEmail, social: widget.social, challenge: challenge)));
    if (mounted && done == true) {
      setState(() {
        if(profile!=null){try{favorites.clear();}catch(_){}}
        rememberEmail = false;
        saveEmail(null);
        logout();
        email.clear();
        password.clear();
        message = '탈퇴 요청이 접수되어 계정 접근을 차단했어요. 인증 계정과 사진 삭제는 처리 중입니다.';
      });
    }
    return done == true;
  }

  Future<void> login() async {
    visiblePassword = false;
    endedDuringLogin.clear();
    final secret = password.text;
    password.clear();
    final address = email.text.trim();
    await widget.api.loginWithPassword(address, secret);
    widget.social?.discardCallback();
    if (!mounted) return;
    if (rememberEmail) saveEmail(address);
    loginEmail = address;
    await finishLogin();
  }

  Future<void> finishLogin() async {
    if (!mounted) return;
    signedIn = true;
    recordedDate = koreanDate(DateTime.now());
    await loadProfile();
  }

  Future<bool> readProfile() async {
    Json? data;
    try {
      data = await widget.api.get('/me');
    } on ApiFailure catch (error) {
      if (error.code != 'PROFILE_REQUIRED') rethrow;
    }
    if (!mounted) return false;
    profile = data;
    final account = draftAccount;
    if (account != null && endedDuringLogin.contains(account)) {
      endFromOtherTab(account);
      return false;
    }
    endedDuringLogin.clear();
    return true;
  }

  Future<void> loadProfile() async {
    if (await readProfile() && mounted) await showProfile();
  }

  Future<void> showProfile() async {
    if (profile == null) {
      try {
        needsConsent = !await widget.api.hasConsent();
      } catch (_) {
        // Asking again is safer than skipping a consent that may be missing.
        needsConsent = true;
      }
      if (!mounted || !signedIn) return;
      editProfile();
      return;
    }
    recoverVisit();
    await loadRecent();
  }

  void editProfile() {
    nickname.text = profile?['nickname'] as String? ?? '';
    food.text = profile?['favoriteFood'] as String? ?? '';
    region.text = profile?['activityRegion'] as String? ?? '';
    message = '';
    editing = true;
    if (pageScroll.hasClients) pageScroll.jumpTo(0);
  }

  Future<void> saveProfile() async {
    final agreed = !needsConsent || consent.currentState!.validate();
    if (nickname.text.trim().isEmpty) {
      message = '닉네임을 입력해 주세요.';
      return;
    }
    if (!agreed) {
      message = '필수 확인 항목을 체크해 주세요.';
      return;
    }
    if (needsConsent) {
      await widget.api.recordConsent(legalVersion);
      if (!mounted || !signedIn) return;
      needsConsent = false;
    }
    final updated = await widget.api.putProfile({
      'nickname': nickname.text.trim(),
      'favoriteFood': food.text.trim(),
      'activityRegion': region.text.trim(),
      if ((profile?['activityRegion'] ?? '') == region.text.trim() && profile?['regionId'] != null)
        'regionId': profile!['regionId'],
    });
    if (!mounted) return;
    profile = updated;
    editing = false;
    homeTop();
    if (recent == null) await loadRecent();
  }

  bool showRecent(Json visit)=>(visit['storeName']??'').toString().toLowerCase().contains(recentTerm) && switch(recentFilter){
    '오늘 방문'=>visit['recordedDate']==koreanDate(DateTime.now()),
    '금액 미입력'=>visit['paidKrw']==null,
    _=>true,
  };

  Future<void> loadRecent() async {
    final result = await widget.api.get('/visits');
    if (!mounted) return;
    if(profile?['id']!=null)await favorites.sync(widget.api);
    if(!mounted)return;
    recent = objects(result['items']);
    growthVersion++;
    monthSummary = result['monthSummary'] as Json?;
    previousMonths = result['previousMonths'] == null ? null : objects(result['previousMonths']);
  }

  final registrationName = GlobalKey();
  final registrationHelp = GlobalKey();

  // DEV-095: the public-data point opens the map; only a pin the member confirms is sent.
  MapPoint? publicPoint, registrationPoint;
  bool registrationFromPublic = false, registrationMapNeeded = false, registrationWrong = false;
  bool get canCheckMap => hasNaverMap || widget.mapBuilder != null;
  void clearRegistrationPoint() {
    publicPoint = registrationPoint = null;
    registrationFromPublic = registrationMapNeeded = registrationWrong = false;
  }

  bool registrationPrefilled = false;

  void fillPublic(PublicRestaurant row) {
    name.text = row.name;
    address.text = row.address;
    // UI-072: 공공데이터 좌표가 있으면 핀 없이 그 위치로 등록한다. 틀리면 ‘위치가 달라요’로 알린다.
    publicPoint = registrationPoint = row.point;
    registrationFromPublic = row.point != null;
    registrationWrong = false;
    registrationMapNeeded = row.point == null && canCheckMap;
    message = registrationMapNeeded ? '공공데이터에 위치가 없어요. 지도에서 식당 위치를 찍어 주세요.' : '';
  }

  // UI-073: 홈의 ‘가까운 식당’에서 고르면 채운 채로 등록을 연다.
  void registerPublic(PublicRestaurant row) {
    if (!mounted || busy) return;
    openRegistration(row.name);
    setState(() {
      registrationPrefilled = true;
      fillPublic(row);
    });
  }

  void openRegistration(String initialName, [StoreReference? reference]) {
    if (!mounted || busy) return;
    if (registering) {
      setState(() => registrationReference = reference);
    } else {
      setState(() {
        registering = true;
        registrationPrefilled = false;
        registrationReference = reference;
        name.text = initialName;
        address.clear();
        clearRegistrationPoint();
        message = '';
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = registrationHelp.currentContext ?? registrationName.currentContext;
      if (mounted && field != null) Scrollable.ensureVisible(field, alignment: .04);
    });
  }

  Future<void> openNaverSearch() async {
    final term = query.text.trim();
    final requested = await Navigator.push<RegistrationRequest>(context, MaterialPageRoute<RegistrationRequest>(
      builder: (_) => NaverSearch(api: widget.api, query: term,
        canRegister: true, useQueryAsName: true),
    ));
    if (requested != null) openRegistration(term, requested.reference);
  }

  Future<void> register() async {
    if (name.text.trim().isEmpty || address.text.trim().isEmpty) {
      message = '식당 이름과 주소를 입력해 주세요.';
      return;
    }
    if (registrationMapNeeded) {
      message = '‘지도에서 위치 선택’으로 실제 식당 위치를 한 번 확인해 주세요.';
      return;
    }
    if (!await dropUnsent()) return;
    final point = registrationPoint;
    final store = await widget.api.post('/stores', {
      'name': name.text.trim(), 'address': address.text.trim(),
      if (point != null) ...{'lat': point.lat, 'lng': point.lon, 'fromPublic': registrationFromPublic,
        if (registrationFromPublic && registrationWrong) 'wrongLocation': true},
    }, requestKey());
    clearRegistrationPoint();
    if (!mounted) return;
    if (savedId != null) startNextVisit(revisit: false);
    selected = store;
    suggesting=false;persistVisit();
    query.text = store['name'] as String;
    stores = null;
    registering = false;
  }

  // Moving on drops the photo and words of a review that is still unsent.
  Future<bool> dropUnsent() async {
    if (savedId == null || !meal.touched) return true;
    final drop = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      scrollable: true,
      title: const Text('저장하지 못한 리뷰가 있어요'),
      content: const Text('다음 기록으로 넘어가면 넣은 사진과 적은 내용이 사라져요. 저장한 방문은 그대로 있어요.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('돌아가기')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('지우고 넘어가기')),
      ]));
    return mounted && signedIn && drop == true;
  }

  Future<void> pickSearchResult(Json store) async {
    if(!await dropUnsent())return;
    if(savedId!=null)startNextVisit(revisit:false);
    recentStores.removeWhere((s)=>s['id']==store['id']);
    recentStores.insert(0,store);
    if(recentStores.length>5)recentStores.removeLast();
    pickStore(store);
  }

  void pickStore(Json store) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {selected=store;stores=null;registering=false;savedId=null;message='';});
    suggesting=false;persistVisit();
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)jumpToRecord();});
  }

  void startNextVisit({required bool revisit}) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      freshMeal();
      if (revisit) {
        query.clear();
      } else {
        selected = null;
      }
      savedId = null;
      amount.clear();
      recordedDate = koreanDate(DateTime.now());
      message = '';
      stores = null;
      registering = false;
    });
    suggesting=false;persistVisit();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) jumpToRecord();
    });
  }

  Widget storeSearch() {
    Future<void> submit() async {
      if (busy || !await dropUnsent()) return;
      if (savedId != null) startNextVisit(revisit: false);
      run(search);
    }

    // Its own node, so the greeting above is not read as the name of the box.
    return Column(children:[Semantics(container:true,child:TextField(
      key: searchField,
      focusNode: searchFocus,
      controller: query,
      enabled: !busy,
      maxLength: 120,
      buildCounter: lateCounter,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        labelText: savedId == null ? '식당 이름, 주소, 메뉴 또는 가격' : '다른 식당 검색',
        suffixIcon: IconButton(
          tooltip: '등록된 식당 검색',
          icon: const Icon(Icons.search),
          onPressed: busy ? null : submit,
        ),
      ),
      onTap:()=>setState(()=>suggesting=true),
      onChanged: (_) => setState(() {
        suggesting=true;
        stores = null;
        registering = false;
      }),
      onSubmitted: (_) => submit(),
    )),
    if(suggesting&&!busy&&stores==null&&!registering)
      StoreSuggestions(api:widget.api,query:query.text.trim(),recent:recentStores,
        clear:()=>setState(recentStores.clear),onPick:pickSearchResult),
    ]);
  }

  Future<void> search() async {
    suggesting=false;
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await widget.api.get('/search?q=${Uri.encodeQueryComponent(query.text.trim())}');
    if (mounted) {
      stores = objects(result['stores']);
      registering = false;
      // Results open under the box; lift it so they are not behind the menu bar.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final box = searchField.currentContext;
        if (mounted && box != null)
          Scrollable.ensureVisible(box, alignment: .04, duration: const Duration(milliseconds: 200));
      });
    }
  }

  // Saved results read as done, not as the amber warnings used for problems.
  bool get succeeded=>message.startsWith('방문을 저장했')||message.startsWith('방문과 리뷰를 저장')||message.startsWith('방문 기록을 갱신');
  Widget notice()=>Semantics(liveRegion:true,child:Container(
    decoration:BoxDecoration(color:succeeded?mint:const Color(0xffffefce),borderRadius:BorderRadius.circular(12)),
    padding:const EdgeInsets.all(12),margin:const EdgeInsets.symmetric(vertical:8),
    child:Row(children:[Icon(succeeded?Icons.check_circle:Icons.info_outline,size:19,color:succeeded?forest:ink),const SizedBox(width:10),
      Expanded(child:Text(message,style:const TextStyle(color:ink)))])));

  Widget monthTile(Json data,{bool current=false}){
    final month=data['month'] as String;
    final visits=data['visitCount'] as int;
    final entered=data['withAmount'] as int;
    final missing=visits-entered;
    final amount=visits==0?'방문 없음':entered==0?'결제액 미입력':won(data['paidKrw']);
    if(current)return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(children:[
      ListTile(
        contentPadding:const EdgeInsets.symmetric(horizontal:20,vertical:4),
        title:Text('${monthLabel(month)} · 방문 $visits건',style:const TextStyle(color:Color(0xffc5e7d1),fontWeight:FontWeight.w600)),
        subtitle:Padding(padding:const EdgeInsets.only(top:6),child:Text(hideCosts?'지출 가림':entered==0?amount:'지출 $amount${missing==0?'':' · 미입력 $missing건'}',
          style:const TextStyle(color:Colors.white,fontSize:19,fontWeight:FontWeight.bold))),
        trailing:const MealArt(52),
        onTap:busy?null:()=>openCalendar(month)),
      if(missing>0)Align(alignment:Alignment.centerLeft,child:Padding(padding:const EdgeInsets.only(left:10),
        child:TextButton.icon(style:TextButton.styleFrom(foregroundColor:apricot),
          icon:const Icon(Icons.edit_outlined,size:18),label:Text('미입력 $missing건 바로 보기'),
          onPressed:busy?null:()=>openCalendar(month,missing:true)))),
    ]));
    return Column(children:[
      ListTile(
        title: Text(hideCosts?'${monthLabel(month)} · 지출 가림':'${monthLabel(month)} · $amount'),
        subtitle: Text('방문 ${visits}건 중 결제액 입력 $entered건'),
        trailing:const Icon(Icons.chevron_right),
        onTap:busy?null:()=>openCalendar(month)),
      if(missing>0)TextButton.icon(
        icon:const Icon(Icons.edit_outlined),
        label:Text('미입력 $missing건 바로 보기'),
        onPressed:busy?null:()=>openCalendar(month,missing:true)),
    ]);
  }

  Future<void> openActivity(int tab) async {
    Set<String> saved={};
    try{saved=favorites.read().toSet();}catch(_){}
    await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>ActivityPage(
      api:widget.api,profile:profile!,saved:saved,initialTab:tab,
      history:[if(monthSummary!=null)monthSummary!,...?previousMonths])));
    if(mounted)await run(loadRecent);
  }

  Widget quickMenu()=>PopupMenuButton<String>(
    tooltip:'홈 바로가기',enabled:!busy,icon:const Icon(Icons.more_vert),
    onSelected:(item){
      final today=koreanDate(DateTime.now());
      final month=today.substring(0,7);
      switch(item){
        case 'today':openCalendar(month,day:int.parse(today.substring(8)));
        case 'album':openCalendar(month,album:true);
        case 'todo':openCalendar(month,unreviewed:true);
        case 'compact':setState(()=>compact=!compact);
        case 'cost':setState(()=>hideCosts=!hideCosts);
        case 'me':openActivity(0);
        case 'profile':setState(editProfile);
        case 'streak':openActivity(1);
        case 'report':openActivity(2);
        case 'tools':openActivity(3);
      }
    },
    itemBuilder:(_)=>[
      for(final option in {
        'me':'내 활동','profile':'프로필 수정',
        'today':'오늘 달력',
        if(widget.api.reviewsEnabled)'album':'이번 달 사진첩',
        if(widget.api.reviewsEnabled)'todo':'이번 달 리뷰 미작성',
        'streak':'연속 기록','report':'기록 분석','tools':'식비 계산기',
        'compact':compact?'성장 카드 펼치기':'성장 카드 접기',
        'cost':hideCosts?'홈 지출 보이기':'홈 지출 가리기',
      }.entries)PopupMenuItem(value:option.key,child:Text(option.value)),
    ]);

  Future<void> openCalendar(String month,{bool missing=false,bool album=false,bool unreviewed=false,int? day}) =>
    openSection(DiarySection.calendar,month:month,missing:missing,album:album,unreviewed:unreviewed,day:day);

  Future<void> chooseDate() async {
    final today = DateTime.parse(koreanDate(DateTime.now()));
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(recordedDate),
      firstDate: DateTime(1900),
      lastDate: today,
      helpText: '방문 날짜 선택',
      cancelText: '취소',
      confirmText: '선택',
    );
    if (mounted && picked != null) {
      setState(() => recordedDate = picked.toIso8601String().substring(0, 10));
      persistVisit();
    }
  }

  // Asks once when the review half is unfinished. null keeps writing.
  Future<bool?> visitOnly() async {
    setState(()=>confirmingVisit=true);
    final only=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('방문만 저장할까요?'),
      content:Text('리뷰로 남기려면 ${meal.missing.join('·')}${meal.missing.last=='메뉴'?'가':'이'} 더 필요해요. 방문만 저장하면 적은 내용은 저장한 뒤 이어서 쓸 수 있어요.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('계속 작성')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('방문만 저장하기')),
      ]));
    if(mounted)setState(()=>confirmingVisit=false);
    return only;
  }

  Future<void> save({bool verify=false}) async {
    final storeId = selected?['id'];
    if (storeId == null) return;
    final text = amount.text.trim();
    final paid = parsePayment(text);
    if (text.isNotEmpty && (paid == null || paid < 0 || paid > 2147483647)) {
      message = '결제액을 0원 이상의 정수로 입력해 주세요.';
      return;
    }
    if (!verify && widget.api.reviewsEnabled && meal.touched && !meal.complete) {
      if (await visitOnly() != true || !mounted) return;
    }
    if (storeId != pendingStore || paid != pendingAmount || pendingDate != recordedDate) {
      final month=recordedDate.substring(0,7);
      final data=await widget.api.get('/visits?month=$month');
      if(!mounted)return;
      final duplicate=objects(data['items']).any((v)=>v['storeId']==storeId&&v['recordedDate']==recordedDate);
      if(duplicate){
        setState(()=>confirmingVisit=true);
        final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
          title:const Text('같은 날 방문한 식당이에요'),
          content:Text("${selected!['name']} · ${dayLabel(recordedDate)}\n별도 방문으로 추가할까요?"),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('추가 저장')),
          ]));
        if(!mounted)return;
        setState(()=>confirmingVisit=false);
        if(confirmed!=true)return;
      }
      key = requestKey();
      pendingDate = recordedDate;
      pendingAmount = paid;
      pendingStore = storeId;
      persistVisit();
    }
    final visit = await widget.api.post('/visits', {
      'storeId': storeId,
      'recordedDate': pendingDate,
      'paidKrw': paid,
    }, key);
    if (!mounted || !signedIn) return;
    query.clear();
    final id = visit['id'] as String;
    savedId = id;
    reviewedId = null;
    persistVisit();
    restoreDraft=null;
    pendingDate = null;
    message = '방문을 저장했습니다.';
    if (verify) {
      await reviewSaved(id);
      return;
    }
    // The visit is safe from here on. A failed review keeps its photo and key
    // in memory so the button below can send the same request again.
    if (widget.api.reviewsEnabled && meal.complete) {
      final sending = meal;
      try {
        final result = await sending.send(widget.api, id);
        if (!mounted || !signedIn) return;
        if (identical(meal, sending)) freshMeal();
        reviewedId = id;
        message = '방문과 리뷰를 저장했어요. ${reviewReward(result)}';
      } catch (error) {
        if (!mounted || !signedIn) return;
        if (error is ApiFailure && error.status == 401) rethrow;
        message = '방문은 저장했고 리뷰는 아직이에요. 아래 버튼으로 이어서 저장해 주세요.'
            '${error is ApiFailure ? ' ${error.message}' : ''}';
      }
    }
    final done = message;
    if (pageScroll.hasClients) pageScroll.jumpTo(0);
    try {
      await loadRecent();
    } on ApiFailure catch (error) {
      if (error.status == 401) rethrow;
      message = '$done 목록을 새로고침해 주세요.';
    } catch (_) {
      message = '$done 목록을 새로고침해 주세요.';
    }
  }

  Future<void> openVisit(String id) async {
    if (!RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$', caseSensitive: false).hasMatch(id)) {
      message = '방문 정보를 확인할 수 없어요. 목록을 새로고침해 주세요.';
      return;
    }
    final visit = await widget.api.get('/visits/$id');
    if (!mounted) return;
    final paid = visit['paidKrw'];
    setState(() => busy = false);
    FocusManager.instance.primaryFocus?.unfocus();
    final reviewCount=visit['reviewCount'] as int?;
    var reveal=!hideCosts;
    final action = await showDialog<_VisitAction>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder:(dialogContext,update)=>AlertDialog(
        title: Text(displayStoreName(visit['storeName'])),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(dayLabel(visit['recordedDate'] as String),style:Theme.of(context).textTheme.titleMedium),
          if(reveal)Text(paid == null ? '결제액 미입력' : '결제액 · ${won(paid)}',style:Theme.of(context).textTheme.titleMedium)
          else TextButton.icon(style:TextButton.styleFrom(padding:EdgeInsets.zero),
            icon:const Icon(Icons.visibility_outlined,size:18),label:const Text('가린 지출 보기'),
            onPressed:()=>update(()=>reveal=true)),
          if(visit['privateNote'] case final String note)Padding(padding:const EdgeInsets.only(top:8),child:Text('개인 메모 · $note')),
          const Divider(height:24),
          if (visit['storeAddress'] case final String address) Text(address,style:const TextStyle(color:muted)),
          if (visit['storeName'] case final String name)
            NaverMapButton(name),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('닫기')),
          if (visit['expenseVersion'] != null)
            TextButton(onPressed: () => Navigator.pop(dialogContext, _VisitAction.edit),
              child: Text(visit.containsKey('canMove')?'방문 · 지출 수정':'내 지출 수정')),
          if (widget.api.reviewsEnabled)
            FilledButton(onPressed: () => Navigator.pop(dialogContext, _VisitAction.reviews),
              child: Text(switch(reviewCount){null=>'메뉴 리뷰',0=>'리뷰 쓰기',_=>'리뷰 $reviewCount개 보기'})),
        ],
      )),
    );
    if (!mounted || action == null) return;
    if (action == _VisitAction.reviews) {
      await Navigator.push<void>(context, MaterialPageRoute<void>(
        builder: (_) => VisitReviews(api: widget.api, visit: visit, showHome:true)));
      if (mounted) setState(() => growthVersion++);
    } else if (action == _VisitAction.edit) {
      final changed = await Navigator.push<bool>(context, MaterialPageRoute<bool>(
        builder: (_) => ExpenseEditor(api: widget.api, visitId: id)));
      if (mounted && changed == true) {
        message = '방문 기록을 갱신했어요.';
        await loadRecent();
      }
    }
  }

  Future<void> backFromHome(bool didPop, Object? result) async {
    if (didPop || ModalRoute.of(context)?.isCurrent != true) return;
    if (recording && !busy) {
      closeRecord();
      return;
    }
    if (busy) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('처리가 끝나면 다시 눌러 주세요.')));
      return;
    }
    final closeForm = registering && !editing;
    final draft = closeForm || editing || meal.touched ||
        (savedId == null && (selected != null || amount.text.isNotEmpty));
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(closeForm ? '식당 등록을 취소할까요?' : '푸드다이어리를 나갈까요?'),
        content: Text(closeForm
            ? '입력 중인 이름과 주소를 지우고 검색 결과로 돌아가요.'
            : draft
                ? '저장하지 않은 내용이 사라질 수 있어요.'
                : kIsWeb ? '브라우저의 이전 페이지로 돌아가요.' : widget.api.keepLogin ? '앱을 닫아요. 로그인은 그대로 유지돼요.' : '앱을 닫아요. 다음에 열 때 다시 로그인해요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(draft ? '계속 작성' : '계속 사용'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(closeForm ? '등록 취소' : '나가기'),
          ),
        ],
      ),
    );
    if (!mounted || leave != true || busy || ModalRoute.of(context)?.isCurrent != true) return;
    if (closeForm) {
      setState(cancelRegistration);
    } else {
      await SystemNavigator.pop();
    }
  }

  void cancelRegistration() {
    registering = false;
    clearRegistrationPoint();
    name.clear();
    address.clear();
    message = '';
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !signedIn,
    onPopInvokedWithResult: backFromHome,
    child: homePage(),
  );

  void openRankings() => Navigator.push(context, MaterialPageRoute<void>(
    builder: (_) => Rankings(api: widget.api, viewer: profile?['id'] as String?)));
  void openFeed() => Navigator.push(context, MaterialPageRoute<void>(
    builder: (_) => PublicFeed(api: widget.api, viewer: profile?['id'] as String?)));

  Widget restoreView() => Center(child: Padding(padding: const EdgeInsets.all(24),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (busy) ...[
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        const Text('로그인 상태를 확인하고 있어요'),
      ] else ...[
        notice(),
        const SizedBox(height: 12),
        FilledButton(onPressed: () => run(openSession), child: const Text('다시 시도')),
        TextButton(onPressed: () => setState(() { logout(); message = ''; }),
          child: const Text('로그인 화면으로')),
      ],
    ])));

  Widget monthCard() => monthSummary==null?const SizedBox.shrink():Card(color:forest,
    margin:const EdgeInsets.symmetric(vertical:14),child:monthTile(monthSummary!,current:true));

  List<Widget> savedPanel(){
    final id=savedId!;
    final unsent=meal.touched;
    return [
      if(message.isNotEmpty)notice(),
      Material(color:mint,borderRadius:BorderRadius.circular(16),child:Padding(padding:const EdgeInsets.fromLTRB(14,6,4,6),child:Row(children:[
        Expanded(child:Text(displayStoreName(selected?['name']),style:Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip:'식당 정보 및 공유',icon:const Icon(Icons.info_outline),
          onPressed:busy?null:()=>openPublicStore(context,widget.api,selected!['id'] as String)),
        star(selected!)]))),
      const SizedBox(height:8),
      if(widget.api.reviewsEnabled&&reviewedId!=id)FilledButton.icon(onPressed:busy?null:()=>run(()=>reviewSaved(id)),
        icon:const Icon(Icons.add_a_photo_outlined),label:Text(unsent?'사진과 리뷰 이어서 저장하기':'사진과 리뷰 남기기')),
      if(reviewedId==id)OutlinedButton.icon(onPressed:busy?null:()=>run(()=>reviewSaved(id)),
        icon:const Icon(Icons.rate_review_outlined),label:const Text('남긴 리뷰 보기 · 공개하기')),
      Wrap(alignment:WrapAlignment.center,children:[
        TextButton(onPressed:busy?null:()=>run(()=>openVisit(id)),child:const Text('방금 저장한 방문 열기')),
        TextButton(onPressed:busy?null:()async{if(await dropUnsent())startNextVisit(revisit:true);},child:const Text('같은 식당 재방문')),
      ]),
      const Divider(height:28),
    ];
  }

  AppBar recordAppBar()=>AppBar(
    leading:IconButton(tooltip:'작성 닫기',icon:const Icon(Icons.close),onPressed:busy?null:closeRecord),
    titleSpacing:0,
    title:Text(displayStoreName(selected!['name'])),
    actions:[TextButton(onPressed:busy?null:()=>setState((){
      selected=null;stores=null;query.clear();message='';suggesting=false;persistVisit();
    }),child:const Text('식당 바꾸기')),const SizedBox(width:4)]);

  List<Widget> recordFields(){
    final store=selected!;
    return [
      Row(children:[
        Expanded(child:Text(store['address'] as String? ?? '',style:const TextStyle(color:muted))),
        IconButton(tooltip:'식당 정보 및 공유',icon:const Icon(Icons.info_outline),
          onPressed:busy?null:()=>openPublicStore(context,widget.api,store['id'] as String)),
        star(store),
      ]),
      if(widget.api.reviewsEnabled)...[
        MealFields(key:ObjectKey(meal),api:widget.api,storeId:store['id'] as String,draft:meal,enabled:!busy,
          pickPhoto:widget.pickPhoto,onChanged:(){if(mounted)setState((){});}),
        const SizedBox(height:12),
      ],
      Row(children:[Expanded(child:OutlinedButton.icon(onPressed: busy ? null : chooseDate, icon:const Icon(Icons.calendar_today_outlined,size:18),label: Text('방문 날짜 · ${dayLabel(recordedDate)}'))),
        PopupMenuButton<int>(tooltip:'방문 날짜 빠른 선택',enabled:!busy,icon:const Icon(Icons.history),
          onSelected:(n)=>setState((){recordedDate=koreanDate(DateTime.now().subtract(Duration(days:n)));persistVisit();}),
          itemBuilder:(_)=>[for(final e in {0:'오늘',1:'어제',2:'그제',7:'일주일 전'}.entries)PopupMenuItem(value:e.key,child:Text(e.value))])]),
      const SizedBox(height:12),
      TextField(controller: amount, enabled: !busy, keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: '결제액 (원, 선택)',suffixIcon:PopupMenuButton<int>(
          enabled:!busy,tooltip:'결제액 빠른 입력',icon:const Icon(Icons.add_circle_outline),
          onSelected:(add){
            if(add==-1){
              splitPayment(context,amount.text).then((n){if(mounted&&n!=null)amount.text=n.toString();});
              return;
            }
            final value=amount.text.trim().isEmpty?0:parsePayment(amount.text);
            if(add==0){amount.clear();return;}
            if(value==null||value<0||value+add>2147483647){
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('결제액을 확인해 주세요.')));return;
            }
            amount.text=(value+add).toString();
          },itemBuilder:(_)=>[const PopupMenuItem(value:-1,child:Text('내 몫 계산')),for(final n in [1000,5000,10000,0])PopupMenuItem(value:n,child:Text(n==0?'비우기':'+${won(n)}'))]))),
      const SizedBox(height:8),
      ValueListenableBuilder(valueListenable:amount,builder:(_,v,child){
        final n=parsePayment(v.text);
        return v.text.trim().isEmpty?const SizedBox.shrink():Text(n==null?'0~2,147,483,647원 사이의 정수를 입력해 주세요.':hideCosts?'지출 가림':'저장할 금액 · ${won(n)}');
      }),
      ValueListenableBuilder<bool?>(valueListenable:draftStatus,builder:(_,ok,child)=>ok==null?const SizedBox.shrink():
        Text(ok?'날짜와 결제액은 이 탭에 임시저장돼요.':'임시저장 실패 · 창을 닫기 전에 저장해 주세요.',style:const TextStyle(color:muted))),
      const SizedBox(height:8),
      if(widget.api.reviewsEnabled&&meal.photo==null&&recordedDate==koreanDate(DateTime.now()))...[
        OutlinedButton.icon(icon:const Icon(Icons.photo_camera_outlined),label:const Text('식당에서 찍어 방문 인증하기'),
          onPressed:busy?null:()=>run(()=>save(verify:true))),
        const Text('선택 사항 · 방문을 먼저 저장하고 촬영 화면으로 넘어가요.',textAlign:TextAlign.center,style:TextStyle(color:muted)),
      ],
      Wrap(alignment:WrapAlignment.center,children:[
        TextButton(onPressed: busy ? null : () => Navigator.push(context,
          MaterialPageRoute<void>(builder: (_) => StoreMenus(api: widget.api, store: store))),
          child: const Text('식당 메뉴 보기')),
        if (widget.api.reviewsEnabled && !widget.api.photoPilot && store['address'] != null)
          TextButton(onPressed: busy ? null : () => Navigator.push(context, MaterialPageRoute<void>(
            builder: (_) => StoreRequests(api: widget.api, correctionOf: store))),
            child: const Text('식당 정보 수정 제안')),
      ]),
    ];
  }

  Widget recordBar()=>Material(color:Colors.white,elevation:4,child:SafeArea(top:false,child:Center(heightFactor:1,
    child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520),child:Padding(padding:const EdgeInsets.fromLTRB(16,8,16,12),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(busy&&!confirmingVisit)const LinearProgressIndicator(),
        if(message.isNotEmpty)notice(),
        if(widget.api.reviewsEnabled)const Padding(padding:EdgeInsets.only(bottom:8),child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          Icon(Icons.lock_outline,size:16,color:muted),SizedBox(width:6),
          Flexible(child:Text('나만 볼 수 있게 저장돼요',style:TextStyle(color:muted)))])),
        FilledButton(onPressed:busy?null:()=>run(save),
          child:Text(!widget.api.reviewsEnabled?'방문 저장':meal.touched?'한 번에 저장':'방문만 저장')),
      ]))))));

  Widget homePage() => Scaffold(
    bottomNavigationBar: recording ? recordBar() : signedIn && profile!=null && !editing
        ? DiaryNavigation(current:DiarySection.home,record:jumpToRecord,
            onSelect:busy?null:(section)=>openSection(section))
        : null,
    appBar: recording ? recordAppBar() : AppBar(title: const FittedBox(fit:BoxFit.scaleDown, child:Row(children:[
      CircleAvatar(backgroundColor:forest,radius:17,child:Icon(Icons.restaurant_menu,color:Colors.white,size:20)),
      SizedBox(width:9),Text('푸드 다이어리')])), actions: [
      if (profile != null)
        IconButton(tooltip: '방문 랭킹', icon: const Icon(Icons.leaderboard_outlined),
          onPressed: busy ? null : openRankings),
      if (profile != null)
        TextButton(onPressed: busy ? null : openFeed, child: const Text('공개 리뷰')),
    ]),
    body: !signedIn && restoring ? restoreView() : !signedIn ? Welcome(fields:[
          TextField(controller: email, textInputAction:TextInputAction.next, enabled: !busy, autofillHints: const [AutofillHints.username], keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(prefixIcon:Icon(Icons.mail_outline),labelText: '이메일')),
          const SizedBox(height:12),
          TextField(controller: password, enabled: !busy, obscureText: !visiblePassword,
            autocorrect: false, enableSuggestions: false, autofillHints: const [AutofillHints.password],
            onSubmitted:(_)=>run(login),
            decoration: InputDecoration(prefixIcon:const Icon(Icons.lock_outline),labelText: '비밀번호',suffixIcon: IconButton(
              tooltip: visiblePassword ? '비밀번호 숨기기' : '비밀번호 보기',
              icon: Icon(visiblePassword ? Icons.visibility_off : Icons.visibility),
              onPressed: busy ? null : () => setState(()=>visiblePassword = !visiblePassword)))),
          CheckboxListTile(contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,
            title:const Text('이 기기에 이메일 기억하기'),value:rememberEmail,
            onChanged:busy?null:(checked){
              setState(()=>rememberEmail=checked==true);
              if(!rememberEmail) saveEmail(null);
            }),
          CheckboxListTile(contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,
            title:const Text('로그인 상태 유지하기'),value:widget.api.keepLogin,
            subtitle:widget.api.keepLogin?null:const Text(kIsWeb?'이 탭을 닫으면 다시 로그인해요':'앱을 완전히 닫으면 다시 로그인해요'),
            onChanged:busy?null:(checked)=>saveKeepLogin(checked==true)),
          if(message.isNotEmpty)notice(),
          FilledButton(onPressed: busy ? null : () => run(login), child: busy ? const SizedBox.square(dimension:20,child:CircularProgressIndicator(strokeWidth:2)) : const Text('로그인')),
          if (!busy && widget.social?.retryConfig == true)
            OutlinedButton(onPressed: () => run(openSession),
              child: const Text('소셜 로그인 다시 시도')),
          for (final provider in widget.social?.providers ?? const <String>[])
            OutlinedButton(onPressed: busy ? null : () => run(() => widget.social!.start(widget.api, provider)),
              child: Text('${providerNames[provider]}로 로그인')),
          const SizedBox(height:14),
          const Text('처음이신가요?',textAlign:TextAlign.center,style:TextStyle(color:muted)),
          const SizedBox(height:4),
          OutlinedButton(onPressed:busy?null:signup,child:const Text('이메일로 회원가입')),
          const Divider(height:28),
          const Text('로그인 없이 둘러보기',textAlign:TextAlign.center,style:TextStyle(color:muted)),
          Wrap(alignment:WrapAlignment.center,children:[
            TextButton.icon(onPressed:busy?null:()=>Navigator.push(context,
              MaterialPageRoute<void>(builder:(_)=>GuestSearch(api:widget.api))),
              icon:const Icon(Icons.search,size:19),label:const Text('식당 찾기')),
            TextButton.icon(onPressed:busy?null:openFeed,
              icon:const Icon(Icons.rate_review_outlined,size:19),label:const Text('공개 리뷰')),
            TextButton.icon(onPressed:busy?null:openRankings,
              icon:const Icon(Icons.leaderboard_outlined,size:19),label:const Text('방문 랭킹')),
          ]),
          const LegalLinks(),
    ]):Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520),
      child: ListView(controller: pageScroll, keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag, padding: const EdgeInsets.all(16), children: [
        Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if (editing) ...[
          JournalHeader(profile == null ? '어떤 이름으로 기록할까요?' : '내 프로필', '닉네임만 입력해도 돼요'),
          const SizedBox(height:18),
          TextField(controller: nickname, enabled: !busy, maxLength: 30, buildCounter: lateCounter,
            decoration: const InputDecoration(labelText: '닉네임 (필수)')),
          const SizedBox(height:12),
          TextField(controller: food, enabled: !busy, maxLength: 80, buildCounter: lateCounter,
            decoration: const InputDecoration(labelText: '관심 음식 (선택)')),
          const SizedBox(height:12),
          TextField(controller: region, enabled: !busy, maxLength: 80, buildCounter: lateCounter,
            decoration: const InputDecoration(labelText: '주요 활동 지역 (선택)', hintText: '예) 서울 마포구')),
          const SizedBox(height:16),
          if (profile == null && needsConsent)
            Form(key: consent, child: ConsentFields(enabled: !busy)),
          FilledButton(onPressed: busy ? null : () => run(saveProfile), child: const Text('프로필 저장')),
          if (profile != null)
            TextButton(onPressed: busy ? null : () => setState(() { editing = false; message = ''; }), child: const Text('취소'))
          else
            TextButton(onPressed: busy ? null : () => setState(() { logout(); message = ''; }), child: const Text('로그아웃')),
          const Divider(height:36),
          if (profile != null || !needsConsent) const LegalLinks(),
          Center(child:TextButton(style:TextButton.styleFrom(foregroundColor:muted,
              textStyle:const TextStyle(fontSize:12,fontWeight:FontWeight.w400)),
            onPressed: busy ? null : () => withdraw(), child: const Text('회원 탈퇴'))),
        ] else if (profile == null) ...[
          if (!busy) OutlinedButton(onPressed: () => run(loadProfile), child: const Text('프로필 다시 불러오기')),
          TextButton(onPressed: busy ? null : () => setState(() { logout(); message = ''; }), child: const Text('로그아웃')),
        ] else if (recording) ...recordFields() else ...[
          if(savedId!=null)...savedPanel(),
          LayoutBuilder(builder:(context,box)=>Row(children:[
            Expanded(child:Text("${profile!['nickname']}님",maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.titleMedium)),
            ConstrainedBox(constraints:BoxConstraints(maxWidth:box.maxWidth*.6),child:LevelChip(api:widget.api,version:growthVersion,expanded:!compact,onTap:()=>setState(()=>compact=!compact))),
            quickMenu(),
          ])),
          if(!compact)Padding(padding:const EdgeInsets.only(top:10),child:GrowthCard(version: growthVersion, api: widget.api)),
          if (profile?['moderationRole'] case final String role)
            OutlinedButton.icon(icon:const Icon(Icons.admin_panel_settings_outlined),
              label:const Text('관리 도구'),onPressed:busy?null:()async{
                final changed=await Navigator.push<bool>(context,MaterialPageRoute<bool>(
                  builder:(_)=>AdminTools(api:widget.api,role:role,onStoreChanged:(id){
                    if(!mounted||selected?['id']!=id)return;
                    setState((){
                      selected=null;savedId=null;amount.clear();query.clear();persistVisit();
                      message='식당 정보가 변경되었어요. 방문한 식당을 다시 선택해 주세요.';
                    });
                  })));
                if(mounted&&changed==true)setState((){
                  stores=null;growthVersion++;recentStores.clear();
                });
              }),
          Padding(key:recordStart,padding:const EdgeInsets.only(top:12,bottom:12),
            child:Semantics(container:true,header:true,child:Text(savedId==null?'오늘 어디서 드셨어요?':'또 어디서 드셨어요?',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontSize:27)))),
          if(restoreDraft!=null)Align(alignment:Alignment.centerLeft,child:TextButton.icon(icon:const Icon(Icons.undo),
            label:const Text('작성하던 기록 되돌리기'),onPressed:busy?null:()=>setState(restoreDraft!))),
          storeSearch(),
          NearbyButton(api:widget.api,onPick:busy?null:pickSearchResult,onRegister:(request)=>openRegistration('',request.reference)),
          if(stores!=null)const SizedBox(height:10),
          if (registering) ...[
            RegistrationHelp(key: registrationHelp, reference: registrationReference,
              name: name, address: address, enabled: !busy, manual: !registrationFromPublic),
            if (widget.api.publicRestaurantsEnabled)
              PublicRestaurantSearch(key: ValueKey(registrationPrefilled), api: widget.api,
                name: () => name.text, enabled: !busy,
                autoSearch: true, prefilled: registrationPrefilled, here: widget.locateQuiet,
                onPick: (row) => setState(() => fillPublic(row))),
            if (registrationFromPublic && registrationPoint != null) ...[
              if (hasNaverMap)
                SizedBox(height: 170, child: naverFrame([registrationPoint], names: [name.text])),
              Row(children: [
                Expanded(child: Text(registrationWrong
                  ? '운영자에게 알려 확인할게요. 등록과 기록은 그대로 돼요.'
                  : '이 위치로 등록돼요.')),
                TextButton(onPressed: busy ? null : () => setState(() => registrationWrong = !registrationWrong),
                  child: Text(registrationWrong ? '알림 취소' : '위치가 달라요')),
              ]),
            ] else ...[
              StoreMapButton(api: widget.api, storeName: () => name.text, address: () => address.text,
                mapBuilder: widget.mapBuilder, initial: () => publicPoint,
                onApply: busy ? null : (point) => setState(() {
                  registrationPoint = point;
                  registrationMapNeeded = false;
                  message = '';
                })),
              if (registrationPoint case final point?)
                Padding(padding: const EdgeInsets.only(bottom: 10),
                  child: Text('지도에서 찍은 위치 · ${point.lat.toStringAsFixed(5)}, ${point.lon.toStringAsFixed(5)}')),
            ],
            TextField(key: registrationName, controller: name, enabled: !busy, maxLength: 120, buildCounter: lateCounter, textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: '식당 이름')),
            const SizedBox(height:12),
            TextField(controller: address, enabled: !busy, maxLength: 240, buildCounter: lateCounter,
              decoration: const InputDecoration(labelText: '식당 주소')),
            const SizedBox(height:12),
            FilledButton(onPressed: busy ? null : () => run(register), child: const Text('등록하고 선택')),
            TextButton(onPressed: busy ? null : () => setState(cancelRegistration), child: const Text('등록 취소')),
            if (widget.api.naverEnabled && query.text.trim().isNotEmpty && !registrationFromPublic)
              TextButton(onPressed:busy?null:openNaverSearch,
                child:const Text('네이버 지역 검색에서 따로 보기')),
          ],
          if(!registering&&stores!=null)...[
            if (stores!.isNotEmpty) Padding(padding:const EdgeInsets.symmetric(vertical:8),
              child:Text('검색 결과 ${stores!.length}곳 · 방문한 식당을 눌러 선택하세요.')),
            for (final store in stores!)
              StoreResult(store,trailing:star(store),onTap:busy?null:()=>pickSearchResult(store)),
            if (stores!.isEmpty && widget.api.publicRestaurantsEnabled)
              PublicNearby(key: ObjectKey(stores), api: widget.api, term: query.text.trim(),
                quiet: widget.locateQuiet, ask: widget.locateAsk, onPick: registerPublic),
            if (stores!.isEmpty)
              if (widget.api.naverEnabled && query.text.trim().isNotEmpty)
                NaverInline(key:ObjectKey(stores),api:widget.api,term:query.text.trim(),
                  empty:'검색된 식당이 없어요. 이름을 줄여 검색하거나 새 식당을 등록해 보세요.',
                  onOpen:busy?null:openNaverSearch)
              else const Text('검색된 식당이 없어요. 이름을 줄여 검색하거나 새 식당을 등록해 보세요.'),
            if (!busy) Padding(padding:const EdgeInsets.only(top:14),child:Column(
              crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Text('찾는 식당이 없나요?',textAlign:TextAlign.center,style:Theme.of(context).textTheme.titleMedium),
                const SizedBox(height:6),
                OutlinedButton.icon(icon:const Icon(Icons.add),label:const Text('새 식당 등록'),
                  onPressed:()=>widget.api.reviewsEnabled&&!widget.api.photoPilot
                    ?Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>
                      StoreRequests(api:widget.api,initialName:query.text.trim())))
                    :openRegistration(query.text.trim())),
                if (query.text.trim().isNotEmpty) ...[
                  if (widget.api.naverEnabled) TextButton(onPressed:openNaverSearch,
                    child:const Text('네이버 지역 검색에서 따로 보기')),
                  NaverMapButton(query.text),
                ],
              ])),
          ],
          if (widget.api.reviewsEnabled && !widget.api.photoPilot)
            TextButton(onPressed: busy ? null : () => Navigator.push(context, MaterialPageRoute<void>(
              builder: (_) => StoreRequests(api: widget.api))), child: const Text('내 식당 신청')),
          if(message.isNotEmpty&&savedId==null)notice(),
          if(!registering&&stores==null&&recent!=null)FrequentStores(
            version:growthVersion,api:widget.api,months:historyMonths(),
            middle:monthCard())
          else monthCard(),
          const Divider(),
          if (previousMonths case final months?)
            ExpansionTile(title: const Text('이전 달 지출 보기'), children: [
              if (months.isEmpty) const ListTile(title: Text('이전 달 방문 기록이 없어요.')),
              for (final month in months)
                monthTile(month),
            ]),
          const SectionTitle(Icons.history,'최근 방문'),
          TextButton(onPressed: busy ? null : () => run(loadRecent), child: const Text('목록 새로고침')),
          if (recent?.isEmpty == true) const Card(child:Padding(padding:EdgeInsets.all(20),child:Column(children:[
            MealArt(88),SizedBox(height:12),Text('아직 저장한 방문이 없어요.'),Text('방문한 식당을 선택해 첫 기록을 남겨 보세요.',textAlign:TextAlign.center),
          ]))),
          if(recent?.isNotEmpty==true)TextField(controller:recentSearch,onTapOutside:(_)=>FocusManager.instance.primaryFocus?.unfocus(),decoration:InputDecoration(labelText:'최근 식당 검색',
            suffixIcon:recentSearch.text.isEmpty?null:IconButton(tooltip:'최근 검색 지우기',icon:const Icon(Icons.clear),onPressed:()=>setState((){recentSearch.clear();recentTerm='';}))),
            onChanged:(s)=>setState(()=>recentTerm=s.trim().toLowerCase())),
          if(recent?.isNotEmpty==true)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Wrap(spacing:6,runSpacing:6,children:[
            VisitOrder(recentOrder,(o)=>setState(()=>recentOrder=o)),
            for(final filter in ['전체','오늘 방문','금액 미입력'])
              ChoiceChip(label:Text(filter),selected:recentFilter==filter,onSelected:(_)=>setState(()=>recentFilter=filter)),
          ])),
          if(recent?.isNotEmpty==true && !recent!.any(showRecent))const Text('최근 20건 중 해당하는 방문이 없어요.'),
          for (final visit in orderedVisits((recent ?? <Json>[]).where(showRecent),recentOrder))
            Card(margin:const EdgeInsets.only(bottom:8),child:ListTile(
              leading:const CircleAvatar(backgroundColor:mint,foregroundColor:forest,child:Icon(Icons.restaurant_outlined,size:20)),
              trailing:const Icon(Icons.chevron_right),title: Text(visitLabel(visit['storeName'],visit['recordedDate'])),
              subtitle: Text(hideCosts?'지출 가림':paymentLabel(visit['paidKrw'])),
              onTap: busy ? null : () {
                run(() => openVisit(visit['id'] as String));
              })),
          TextButton(onPressed: busy ? null : () async {
            await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SanctionsPage(api:widget.api)));
            if(mounted)setState(()=>growthVersion++);
          },child:const Text('내 이용 내역 · 이의 신청')),
          TextButton(onPressed: busy ? null : () => setState(() { logout(); message = ''; }), child: const Text('로그아웃')),
        ],
        if (busy && !confirmingVisit && !recording) const LinearProgressIndicator(),
        if (message.isNotEmpty && (editing || profile==null)) notice(),
        ]),
      ]),
    )),
  );
}
