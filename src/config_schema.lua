-- src/config_schema.lua
-- [세부 설정] 화면의 탭 · 묶음 · 항목 이름 · 설명
--   탭 하나에 항목이 너무 많지 않게 나누고, 같은 성격끼리는 묶음(group)으로 모음
--   { 경로, 이름, 설명 }.  여기 없는 config 항목은 마지막 [기타] 탭에 자동으로 나옴
local FLOWERS = {
    { "01_salgu", "살구" }, { "02_gaenari", "개나리" }, { "03_halmi", "할미꽃" }, { "04_cheoljjuk", "철쭉" },
    { "05_neungso", "능소화" }, { "06_geumnang", "금낭화" }, { "07_mulmang", "물망초" }, { "08_dalgaebi", "달개비" },
    { "09_yongdam", "용담" }, { "10_baekmok", "백목련" }, { "11_heukjang", "흑장미" }, { "12_clover", "클로버" },
}
local function perFlower(prefix, what, unit)
    local t = {}
    for _, f in ipairs(FLOWERS) do
        t[#t + 1] = { prefix .. "." .. f[1], f[2], f[2] .. "의 " .. what .. "을(를) 옮겨요. {가로, 세로}, " .. unit .. ". +는 오른쪽/아래." }
    end
    return t
end

local S = {
    { name = "화면·도트", groups = {
        { name = "도트 배율", items = {
            { "pixel.scale", "게임 화면 배율", "도트 1칸이 화면 몇 픽셀인지. auto = 창 크기와 원판 반지름으로 자동." },
            { "pixel.minScale", "최소 배율", "auto 일 때 이보다 작아지지 않음." },
            { "pixel.uiScale", "꽃 선택·타이틀 배율", "꽃 선택 화면과 타이틀의 도트 배율. auto = 창 크기에 맞춤." },
        } },
        { name = "보드 크기", items = {
            { "board.discR", "원판 반지름", "원판 반지름(도트). 바꾸면 보드 그림도 다시 만들어야 해요(tools/gen_assets.py)." },
            { "board.radiusDivisor", "보드 높이 비율", "보드가 차지하는 높이 = 원판 반지름 × 이 값. 배율 자동 계산에 쓰임." },
            { "board.topMargin", "보드 위 여백", "보드 위 여백(화면 px)." },
            { "board.bottomMargin", "보드 아래 여백", "보드 아래 여백(화면 px)." },
        } },
        { name = "글꼴", items = {
            { "font.path", "글꼴 파일", "게임 글꼴 파일 경로 (font 폴더 안)." },
            { "font.base", "기본 글자 크기", "글자 배율 1일 때의 글자 크기(px)." },
        } },
    } },
    { name = "보드·배경", groups = {
        { name = "보드 꾸밈", items = {
            { "board.shadowAlpha", "보드 그림자", "떠 있는 보드 아래 그림자 진하기(0~1)." },
            { "board.sprouts", "새싹 수", "보드 위에서 흔들리는 새싹 수." },
            { "board.lightBeam", "빛줄기", "화면 위 비스듬한 빛줄기를 켜고 끔." },
            { "board.lightCount", "빛줄기 수", "빛줄기 개수." },
            { "board.lightAlpha", "빛줄기 밝기", "빛줄기 밝기(0~1)." },
        } },
        { name = "원판 표시 색", items = {
            { "board.hoverDash", "호버 점선 색", "원판을 돌릴 차례에 마우스를 올린 원판의 움직이는 점선 색 (R G B)." },
            { "board.lockHover", "잠긴 원판 호버 색", "잠긴 원판(결계)에 마우스를 올렸을 때 자물쇠와 점선 색 (R G B)." },
        } },
        { name = "배경", items = {
            { "scene.horizon", "지평선 높이", "하늘과 들판의 경계 높이(화면 높이 비율)." },
            { "scene.cloudSpeed", "구름 속도", "구름이 흘러가는 속도." },
            { "scene.pollen", "꽃가루 수", "공중에 떠다니는 꽃가루 수." },
        } },
        { name = "시작 연출", items = {
            { "intro.time", "보드 올라오는 시간", "게임 시작 때 보드가 아래에서 올라오는 시간(초)." },
            { "intro.rise", "올라오는 거리", "화면 높이의 몇 배 아래에서 올라오는지." },
        } },
    } },
    { name = "말·원판", groups = {
        { name = "말", items = {
            { "piece.style", "말 무늬", "말 그림 종류 (plain / petal / stone / seed). 클릭해서 바꿈." },
            { "piece.scale", "말 크기", "말 전체 크기 배율. 1 = 기본, 1.1 = 10% 크게. 모든 화면의 말에 적용." },
            { "piece.shadow", "말 그림자", "말 아래 그림자 진하기(0~1)." },
            { "piece.dropScale", "놓을 때 크기", "말을 놓는 순간 이만큼 커졌다가 제 크기로." },
            { "piece.dropTime", "놓는 시간", "말이 놓이며 줄어드는 시간(초)." },
        } },
        { name = "원판 선택·회전", items = {
            { "selection.moveTime", "선택 이동 시간", "선택 표시가 다른 원판으로 슥 옮겨 가는 시간(초)." },
            { "selection.fadeTime", "선택 나타나는 시간", "선택 표시가 나타나고 사라지는 시간(초)." },
            { "selection.alpha", "선택 색 진하기", "선택한 원판에 덮는 색의 진하기(0~1)." },
            { "selection.glow", "선택 빛", "선택한 원판에 더하는 빛(0~1)." },
            { "selection.brighten", "선택 색 밝히기", "꽃 색을 흰색 쪽으로 밝게(칙칙함 방지, 0~1)." },
            { "discRotate.time", "원판 회전 시간", "원판이 한 칸 돌아가는 연출 시간(초)." },
            { "replay.dropTime", "되짚기 말 시간", "지난 턴을 볼 때 말이 놓이는 연출 시간(초)." },
        } },
    } },
    { name = "핀·꽃 피우기", groups = {
        { name = "핀 위치", items = {
            { "pin.homeX", "대기 가로", "핀 대기 위치: 보드 중심에서 왼쪽으로 ×R." },
            { "pin.homeY", "대기 세로", "핀 대기 위치: 보드 중심보다 아래로 ×R." },
            { "pin.gap", "두 핀 간격", "두 핀이 함께 뜰 때 서로 떨어진 거리(×R)." },
            { "pin.offsetX", "그림 보정 가로", "핀 그림 위치 보정(도트, 왼쪽 +)." },
            { "pin.offsetY", "그림 보정 세로", "핀 그림 위치 보정(도트, 아래 +)." },
        } },
        { name = "핀 조작", items = {
            { "pin.radius", "집는 반지름", "핀을 집을 수 있는 반지름(×R)." },
            { "pin.snapR", "달라붙는 거리", "원판 중앙에서 이 거리 안이면 달라붙음(×R)." },
            { "pin.headLift", "머리 높이", "바늘 끝에서 핀 머리까지 높이(도트)." },
            { "pin.textScale", "안내 글자 크기", "핀 안내 글자 배율." },
        } },
        { name = "꽃 피우기", items = {
            { "bloom.radius", "꽃 크기", "피어나는 꽃의 반지름(×R)." },
            { "bloom.mul", "꽃 배율", "꽃 그림 배율." },
            { "bloom.pixelMul", "꽃 도트 배율", "꽃 그림의 도트 배율. auto = 자동." },
            { "bloom.petals", "꽃잎 수", "꽃이 필 때 흩날리는 꽃잎 수." },
            { "bloom.sparkles", "반짝이 수", "꽃이 필 때 반짝이 수." },
            { "bloom.absorbTime", "빨려 드는 시간", "말들이 원판 중앙으로 빨려 드는 시간(초)." },
            { "bloom.growTime", "피는 시간", "꽃이 피어나는 시간(초)." },
        } },
    } },
    { name = "승리 화면", groups = {
        { name = "승리 화면", items = {
            { "victory.delay", "시작 대기", "꽃이 핀 뒤 보드가 움직이기 시작할 때까지(초)." },
            { "victory.slideTime", "보드 이동 시간", "보드가 왼쪽으로 옮겨 가는 시간(초)." },
            { "victory.panelW", "멘트 폭", "오른쪽 축하 멘트 자리 폭(화면 px)." },
            { "victory.lineY", "첫 줄 높이", "축하 멘트 첫 줄 높이(화면 높이 비율)." },
            { "victory.lineGap", "줄 간격", "멘트 줄 간격(화면 px)." },
            { "victory.sentenceScale", "멘트 글자 크기", "\"…이 먼저 피었습니다.\" 글자 배율." },
            { "victory.confetti", "꽃잎 흩날림", "이긴 꽃의 꽃잎이 화면 위에서 흩날림." },
        } },
    } },
    { name = "게임 화면 글자", groups = {
        { name = "TURN 글자", items = {
            { "turn.x", "가로 위치", "왼쪽 위 TURN 글자 위치(도트)." },
            { "turn.y", "세로 위치", "왼쪽 위 TURN 글자 위치(도트)." },
            { "turn.scale", "글자 크기", "TURN 글자 배율." },
        } },
        { name = "꽃 이름 (오른쪽 아래)", items = {
            { "flowerName.rightMargin", "오른쪽 여백", "화면 오른쪽에서 떨어진 거리(도트)." },
            { "flowerName.bottomMargin", "아래 여백", "화면 아래에서 떨어진 거리(도트)." },
            { "flowerName.scale", "앞 이름 크기", "지금 차례인 꽃 이름 배율." },
            { "flowerName.backScale", "뒤 이름 크기", "상대 꽃 이름 배율." },
            { "flowerName.backGap", "앞뒤 간격", "두 이름 사이 간격(도트)." },
            { "flowerName.backDrop", "뒤 이름 내림", "뒤 이름을 아래로 내리는 정도(도트)." },
            { "flowerName.backAlpha", "뒤 이름 진하기", "뒤 이름 불투명도(0~1)." },
            { "flowerName.backDim", "뒤 이름 어둡기", "뒤 이름을 어둡게 하는 정도(0~1, 작을수록 어두움)." },
            { "flowerName.duration", "자리 바꿈 시간", "차례가 바뀔 때 두 이름이 자리를 바꾸는 시간(초)." },
            { "flowerName.orbitH", "자리 바꿈 높이", "자리를 바꿀 때 도는 궤도 높이(도트)." },
            { "flowerName.swing", "자리 바꿈 흔들림", "자리를 바꿀 때 좌우로 흔들리는 폭(도트)." },
        } },
    } },
    { name = "버튼·메뉴", groups = {
        { name = "턴 확정 버튼", items = {
            { "confirmBtn.x", "가로 위치", "보드 중심에서 오른쪽으로 ×R." },
            { "confirmBtn.w", "폭", "버튼 폭(화면 px)." },
            { "confirmBtn.h", "높이", "버튼 높이(화면 px)." },
            { "confirmBtn.scale", "글자 크기", "버튼 글자 배율." },
            { "confirmBtn.resetW", "되돌리기 폭", "[되돌리기] 버튼 폭(화면 px)." },
            { "confirmBtn.resetH", "되돌리기 높이", "[되돌리기] 버튼 높이(화면 px)." },
            { "confirmBtn.gap", "버튼 간격", "두 버튼 사이 간격(화면 px)." },
        } },
        { name = "오른쪽 위 메뉴", items = {
            { "menu.marginRight", "오른쪽 여백", "메뉴 버튼의 오른쪽 여백(화면 px)." },
            { "menu.y", "위 여백", "메뉴 버튼의 위 여백(화면 px)." },
            { "menu.buttonSize", "버튼 크기", "햄버거 버튼 크기(화면 px)." },
            { "menu.width", "펼침 폭", "펼친 메뉴 폭(화면 px)." },
            { "menu.itemH", "항목 높이", "메뉴 항목 높이(화면 px)." },
            { "menu.itemGap", "항목 간격", "메뉴 항목 사이 간격(화면 px)." },
            { "menu.scale", "글자 크기", "메뉴 글자 배율." },
            { "menu.rowH", "턴 목록 줄 높이", "되짚기 턴 목록 한 줄 높이(화면 px)." },
            { "menu.tipWidth", "기보 말풍선 폭", "되짚기 기보 말풍선 폭(화면 px)." },
        } },
    } },
    { name = "타이틀", groups = {
        { name = "타이틀", items = {
            { "titleLayout.titleY", "로고 높이", "로고 위치(화면 높이 비율)." },
            { "titleLayout.titleScale", "로고 크기", "로고 배율." },
            { "titleLayout.subGap", "부제 간격", "로고와 부제 사이(화면 px)." },
            { "titleLayout.subScale", "부제 크기", "부제 글자 배율." },
            { "titleLayout.buttonsY", "버튼 높이", "버튼 묶음 위치(화면 높이 비율)." },
            { "titleLayout.buttonW", "버튼 폭", "버튼 폭(화면 px)." },
            { "titleLayout.buttonH", "버튼 높이(크기)", "버튼 높이(화면 px)." },
            { "titleLayout.buttonGap", "버튼 간격", "버튼 사이 간격(화면 px)." },
            { "titleLayout.buttonScale", "버튼 글자 크기", "버튼 글자 배율." },
        } },
    } },
    { name = "꽃 선택: 들판", groups = {
        { name = "꽃 배치", items = {
            { "garden.rowY", "뿌리 높이", "꽃 뿌리 기준 높이(화면 높이 비율)." },
            { "garden.arcSpread", "부채 각도", "꽃이 펼쳐지는 부채꼴 각도(도)." },
            { "garden.arcRx", "가로 반지름", "부채꼴 가로 반지름(화면 폭 비율)." },
            { "garden.arcRy", "세로 처짐", "부채꼴 세로 처짐(도트)." },
            { "garden.stemTilt", "줄기 기울기", "바깥쪽 꽃일수록 줄기가 기우는 비율." },
            { "garden.stemShort", "짧은 줄기", "엇갈린 앞줄 줄기 길이(도트)." },
            { "garden.stemLong", "긴 줄기", "엇갈린 뒷줄 줄기 길이(도트)." },
            { "garden.swayAngle", "흔들림 각도", "들판 꽃이 좌우로 기우는 최대 각도(도). 4도 단위로 끊겨 움직임." },
        } },
        { name = "글자·꾸밈", items = {
            { "garden.nameScaleMax", "꽃 이름 최대 크기", "꽃 이름 글자 최대 배율." },
            { "garden.titleY", "안내 문구 높이", "위쪽 안내 문구 높이(화면 px)." },
            { "garden.titleScale", "안내 문구 크기", "위쪽 안내 문구 배율." },
            { "garden.butterflies", "나비 수", "들판을 나는 나비 수." },
        } },
    } },
    { name = "꽃 선택: 바구니", groups = {
        { name = "바구니 속 꽃", items = {
            { "garden.basketSide", "좌우 거리", "바구니 가운데에서 두 꽃까지 거리(도트)." },
            { "garden.basketTilt", "기울기", "바구니 속 꽃 기울기(라디안)." },
            { "garden.basketStem", "줄기 길이", "바구니 속 꽃 줄기 길이(도트)." },
            { "garden.plantTime", "꽂히는 시간", "꽃이 바구니에 꽂히는 연출 시간(초)." },
        } },
        { name = "바구니 당기기", items = {
            { "garden.basketLift", "아래 여백", "바구니 아래 여백(도트, 안내 글자 자리)." },
            { "garden.dropMargin", "담기는 높이", "바구니 위 이만큼 높이부터 놓으면 담김(도트)." },
            { "garden.pullThreshold", "당김 고정 거리", "바구니를 이만큼(도트) 당기면 '쑥' 고정." },
            { "garden.pullSnap", "고정 때 더 들어감", "고정될 때 더 들어가는 거리(도트)." },
        } },
        { name = "시작 연출", items = {
            { "garden.petalCount", "흩어지는 꽃잎 수", "고르지 않은 꽃 하나당 흩어지는 꽃잎 수." },
            { "garden.sinkDelay", "가라앉기 대기", "바구니가 가라앉기 시작할 때까지(초)." },
            { "garden.sinkTime", "가라앉는 시간", "바구니가 가라앉는 시간(초)." },
            { "garden.startWait", "보드 대기", "바구니가 다 사라진 뒤 보드가 올라오기까지(초)." },
        } },
        { name = "안내·이름 글자", items = {
            { "garden.hintScale", "아래 안내 크기", "화면 맨 아래 안내 문구 배율." },
            { "garden.hintFromBottom", "아래 안내 높이", "화면 아래에서 안내 문구까지(도트)." },
            { "garden.askScale", "확인 문구 크기", "\"게임을 시작하시겠습니까?\" 배율." },
            { "garden.sideMargin", "양쪽 여백", "양쪽 아래 PLAYER/꽃 이름의 옆 여백(화면 px)." },
            { "garden.sideBottom", "양쪽 아래 여백", "양쪽 아래 PLAYER/꽃 이름의 아래 여백(화면 px)." },
            { "garden.sideNameScale", "꽃 이름 크기", "양쪽 아래 꽃 이름 배율." },
            { "garden.sideLabelScale", "PLAYER 크기", "양쪽 아래 PLAYER 글자 배율." },
        } },
    } },
    { name = "꽃 선택: 꽃별 위치", groups = {
        { name = "꽃송이 위치 (flowerOffset)", closed = true, items = perFlower("garden.flowerOffset", "꽃송이", "도트") },
        { name = "꽃 이름 위치 (nameOffset)", closed = true, items = perFlower("garden.nameOffset", "이름", "화면 px") },
    } },
}
return S
