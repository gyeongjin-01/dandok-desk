# 체킹 뉴스데스크 작업 가이드 & 주소 모음

## 1. 주요 주소
- **로컬 개발 주소 (미리보기창 / 테스트창)**: http://localhost:3000/
  - 내 PC에서만 열리는 작업용 화면 (파일 수정 시 자동 새로고침 + 5분마다 RSS 자동 수집)
- **라이브 주소 (본 사이트 / 배포 주소)**: https://jkjnews.vercel.app/
  - 인터넷에 공개된 실제 서비스 주소 (모바일·타 PC에서도 접속 가능 · 기존 `https://dandok-desk.vercel.app/`도 함께 유지)
- **GitHub 저장소**: https://github.com/gyeongjin-01/dandok-desk

## 2. 작업 폴더 및 주요 파일
- 작업 폴더: `C:\desk\dandok-desk`
- 웹 화면: `index.html` (PC/모바일 별도 모드 + PWA `manifest.json`)
- 수집·분석 스크립트: `collect.ps1` (90개 언론사 RSS + 17개 증권사 금감원 DART 공시 + 14일 히스토리 누적 + 08:30 모닝 브리핑 + 보도자료 분리)
- 언론사 피드 목록: `feeds.json` (73개 언론사, 90개 피드)
- 수집 데이터: `data/exclusives.js`, `data/exclusives.json`
- 외부(모바일) 자동 수집·배포: `.github/workflows/collect.yml` (PC 꺼놔도 20분마다 자동 갱신)
- 로컬 5분 자동수집(Windows 스케줄러 등록): `자동수집_5분등록.bat`

## 3. 배포 방식 (CLI)
- GitHub CLI(`gh`) + Vercel CLI(`vercel`) 연동 완료
- 로컬 확인 후 배포 요청 시 `git push origin main` + `vercel --prod --yes` 실행
