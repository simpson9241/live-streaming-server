# NGINX와 FFmpeg로 라이브 송출과 VOD 실습하기

OBS로 보내는 실시간 화면과 디스크에 저장된 영상을 같은 서버에서 어떻게 재생할 수 있을까? 2020년 원본 사용 설명서는 OBS에서 송출하고 VLC에서 재생하는 절차와 파일 변환 메뉴를 함께 다룬다. 이 실습의 목표는 영상을 서버로 보내는 과정, 서버가 재생 목록과 조각 파일을 만드는 과정, 플레이어가 이를 읽는 과정을 구분해 보는 것이다.

## 영상이 이동하는 세 경로

| 입력 | 처리 | 같은 머신의 VLC에서 열 주소 |
| --- | --- | --- |
| OBS 또는 메뉴 3의 FFmpeg | RTMP로 NGINX의 `live` 앱에 송출한다. 녹화와 HLS 생성은 하지 않는다. | `rtmp://127.0.0.1/live/test` |
| OBS 또는 메뉴 3의 FFmpeg | RTMP로 `vod` 앱에 송출하면 nginx-rtmp 모듈이 HLS 재생 목록과 TS 조각을 만든다. | `http://127.0.0.1:8080/vod/test.m3u8` |
| 메뉴 4의 로컬 파일 | FFmpeg가 H.264/AAC로 변환하여 전체 HLS 목록과 조각을 디스크에 쓴다. RTMP를 거치지 않는다. | `http://127.0.0.1:8080/vod/clip/index.m3u8` |

RTMP는 TCP 1935를 사용한다. HLS에서는 플레이어가 HTTP 8080으로 `.m3u8` 목록을 받은 뒤 거기에 적힌 `.ts` 파일들을 요청한다. 이름이 `vod`인 RTMP 앱도 실시간 입력을 받는다. `hls_cleanup off`로 이전 조각이 남아도 재생 목록에 방송 전체가 남는다는 보장은 없다. 디스크 사용량을 확인하고 파일 변환과 실시간 송출에는 서로 다른 이름을 쓴다.

## 먼저 안전하게 확인하기

실습에는 [main 브랜치](https://github.com/simpson9241/live-streaming-server/tree/main)의 [실행 스크립트](./livestream.sh)와 [설정 템플릿](./configure.txt)을 사용한다.

> **경고** 2020년 구현을 보존한 [original 태그](https://github.com/simpson9241/live-streaming-server/tree/original)는 열람 전용이다. 해당 버전의 스크립트를 실행하면 시스템 설정이 비워지거나 사용자 파일과 패키지가 삭제될 수 있다.

```bash
git clone --branch main https://github.com/simpson9241/live-streaming-server.git
cd live-streaming-server
bash -n livestream.sh
bash test.sh
```

메뉴 1과 5는 번호만 남겼다. 출처 검증 없는 관리자 빌드와 기존 패키지·홈 파일 삭제 코드는 제거했다. 실습에는 공식 Ubuntu 패키지 nginx, nginx-common, libnginx-mod-rtmp, ffmpeg가 준비된 폐기 가능한 Linux 환경을 쓴다. 시스템 서비스를 자동으로 시작하는 설치 방식은 피한다. 실습이 끝나면 전용 환경을 폐기한다.

## 사용자 전용 실습 환경 준비

Bash, GNU coreutils, nginx 실행 파일이 PATH에 있어야 한다. 일반 사용자로 진행하고 sudo로 스크립트를 실행하지 않는다. 다른 서비스가 1935 또는 8080을 사용한다면 중단하고 별도 환경을 준비한다. 아래는 Ubuntu 패키지 기본 위치를 가정한다. 패키지를 별도로 풀었다면 [통합 테스트](./integration.sh)처럼 모듈과 mime.types 경로를 바꾼다.

```bash
(
  set -eu
  umask 077
  lab="$HOME/.local/share/stream-lab"
  [[ $HOME =~ ^/[a-zA-Z0-9_./-]+$ ]]
  mkdir -p "$HOME/.local/share"
  mkdir "$lab"
  mkdir "$lab/tmp" "$lab/vod"
  cp /etc/nginx/mime.types "$lab/"
  sed "s|/LAB/|$lab/|g" configure.txt > "$lab/configure.txt"
  printf 'events {}\nerror_log stderr;\npid nginx.pid;\n' > "$lab/nginx.conf"
  bash livestream.sh --configure
)
```

처음 한 번만 준비한다. 같은 계정의 워커와 FFmpeg가 전용 폴더 안에서 읽고 쓴다. 상위 경로 탐색 권한과 여유 공간을 확인한다. 실시간 HLS 조각은 자동 삭제되지 않으므로 용량을 제한하고 실습 후 전용 환경에서 정리한다. 인증·TLS가 없어 같은 머신의 다른 사용자도 접근할 수 있다.

## 송출과 재생

1. `bash livestream.sh`의 2번에서 시작(1), 설정 다시 읽기(2), 중지(3), 돌아가기(4)를 선택한다. 6번은 메뉴만 종료한다.
2. OBS 사용자 지정 서버는 `rtmp://127.0.0.1:1935/live` 또는 `rtmp://127.0.0.1:1935/vod`, 키는 `test`로 설정한다. 메뉴 3은 읽을 수 있는 로컬 파일 경로와 키까지 붙인 주소(예: `rtmp://127.0.0.1:1935/live/test`)를 받는다. H.264 영상을 복사하고 오디오는 AAC로 변환해 한 번 송출한다.
3. 메뉴 4는 파일 경로와 출력 이름 `clip`을 받는다. `vod/clip/`을 새로 만들고 목록과 조각을 쓴다. 키와 출력 이름은 영문·숫자·밑줄·하이픈만 쓴다. 실패한 변환도 폴더를 남기므로 새 이름으로 재시도한다.
4. 표에 있는 주소를 VLC의 네트워크 스트림 열기에 입력한다. 실시간 HLS는 첫 조각이 완성될 때까지 기다린다.

## 설정 적용과 복구

실습 폴더의 `configure.txt`를 검토한 뒤 `bash livestream.sh --configure`를 실행한다. 전용 `nginx.conf` 전체를 교체하므로 기존 지시문은 병합되지 않는다. 스크립트는 잠금을 잡고 후보를 같은 NGINX로 검사한 후 원본의 내용·모드·소유권·시각을 백업한다. 변경 여부를 다시 확인하고 같은 폴더 안에서 원자적으로 교체한 뒤 적용 경로를 재검증한다. 출력된 백업 파일명을 기록한다.

```bash
# 실제 출력된 파일명으로 교체
bash livestream.sh --restore nginx.conf.bak.A1b2C3
```

복구도 같은 검증과 백업 절차를 거친다. 자동 롤백이나 자동 재시작은 없다. 최종 검사 실패 시 다시 읽기를 보류하고 직전 백업으로 복원한다. 실행 중이라면 성공 후 메뉴 2 → 2로 다시 읽히고 표준 오류와 재생 결과를 확인한다. 외부 편집기는 잠금을 따르지 않으므로 동시에 수정하지 않는다. 특수 ACL·보안 레이블 복원은 보장하지 않는다.

## 검증 범위

Git Bash에서 문법과 임시 파일 회귀 검사를 실행했다. Windows에서는 디렉터리 모드 검사를 모의 처리한다. [GitHub Actions](https://github.com/simpson9241/live-streaming-server/actions/workflows/stream.yml?query=branch%3Amain)는 main에 푸시하거나 main 대상 풀 리퀘스트를 열고 갱신할 때 Ubuntu에서 실행된다. [테스트 작업](./.github/workflows/stream.yml)은 임시 홈과 루프백에서 합성 H.264/AAC, RTMP 직접 중계, HTTP HLS 목록·TS 수신과 영상 디코딩, 파일 VOD 및 설정 복원을 검사한다. OBS·VLC GUI, 원격 접속, 실제 운영 환경과 장시간 부하는 검증하지 않았다.

## 출처

2020년 8월 12일부터 9월 1일까지 study master 16742fe1826b91f7c90fc9e91f7c0b2f47c59d72의 livestreamingserver 관련 커밋 54개를 루트로 옮겼다. `original` 태그는 초기 `bash_files`부터 통합 스크립트까지 작성자 이름·시각·메시지를 보존한다. 개인 이메일은 GitHub 비공개 주소로, 홈 경로와 사설 IP는 예시 값으로 바꿨다. `main`은 기존 송출·변환 함수와 메뉴 구조를 유지하면서 시스템 설정과 분리하고 777 권한 부여 및 같은 파일로의 리다이렉션을 제거했다.
