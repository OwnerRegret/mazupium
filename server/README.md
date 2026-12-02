# 마주피움 온라인 중계 서버

Node.js 18 이상. 방 코드(4글자)로 사람을 묶고, 수·이모지·핑·이름만 전달합니다. 판 규칙은 서버가 모르고 각 브라우저가 계산합니다. 기록은 저장하지 않고 메모리에만 둡니다 (서버를 끄면 방이 사라짐).

## 실행

```
cd server
npm install
node server.js
```

환경 변수
- PORT : 포트 (기본 8080)
- ALLOWED_ORIGINS : 접속을 허용할 웹 주소를 쉼표로. 예) `https://내이름.itch.io,https://html-classic.itch.zone` . 비우면 모든 Origin 허용(시험용).
- 그 외 한도(방 수 500, 방당 인원 12 등)는 `server.js` 맨 위 상수.

## 시험

```
cd server
npm test        # 방 만들기·입장·자리·AI 자리·수 전달·관전·끊김까지
```

## 연결

웹판은 `server-config.js` 의 주소로 WebSocket 을 엽니다. 게임 페이지가 https 이면 서버 주소도 반드시 `wss://` 여야 하므로, 서버 앞에 TLS(https) 를 붙여야 합니다 (nginx/Caddy 같은 프록시, 또는 TLS 를 해 주는 호스팅).
