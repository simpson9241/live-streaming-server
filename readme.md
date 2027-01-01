# NGINX와 FFmpeg로 라이브 송출과 VOD 실습하기

OBS로 보내는 실시간 화면과 디스크에 저장된 영상을 같은 서버에서 어떻게 재생할 수 있을까? 2020년 [원본 사용 설명서](https://github.com/simpson9241/study/blob/16742fe1826b91f7c90fc9e91f7c0b2f47c59d72/livestreamingserver/readme.md)는 OBS에서 송출하고 VLC에서 재생하는 절차와 파일 변환 메뉴를 함께 다룬다. 이 실습의 목표는 영상을 서버로 보내는 과정, 서버가 재생 목록과 조각 파일을 만드는 과정, 플레이어가 이를 읽는 과정을 구분해 보는 것이다.

## 영상이 이동하는 세 경로

| 입력 | 처리 | 같은 머신의 VLC에서 열 주소 |
| --- | --- | --- |
| OBS 또는 메뉴 3의 FFmpeg | RTMP로 NGINX의 `live` 앱에 송출한다. 녹화와 HLS 생성은 하지 않는다. | `rtmp://127.0.0.1/live/test` |
| OBS 또는 메뉴 3의 FFmpeg | RTMP로 `vod` 앱에 송출하면 nginx-rtmp 모듈이 HLS 재생 목록과 TS 조각을 만든다. | `http://127.0.0.1/vod/test.m3u8` |
| 메뉴 4의 로컬 파일 | FFmpeg가 H.264/AAC로 변환하여 전체 HLS 목록과 조각을 디스크에 쓴다. RTMP를 거치지 않는다. | `http://127.0.0.1/vod/clip.m3u8` |

RTMP는 TCP 1935를 사용한다. HLS에서는 플레이어가 HTTP 80으로 `.m3u8` 목록을 받은 뒤 거기에 적힌 `.ts` 파일들을 요청한다. 이름이 `vod`인 RTMP 앱도 실시간 입력을 받는다. `hls_cleanup off`로 이전 조각이 남아도 재생 목록에 방송 전체가 남는다는 보장은 없다. 디스크 사용량을 확인하고 파일 변환과 실시간 송출에는 서로 다른 이름을 쓴다.

## 먼저 안전하게 확인하기

이 설명은 `refactor-original` 기준이다. **원본 보존용 `main`의 설치 메뉴는 실행하지 않는다.** 기존 설정을 비울 수 있고 파일과 폴더에 쓰기 권한을 과도하게 부여한다.

```bash
git switch refactor-original
bash -n livestream.sh
bash test.sh
```

Git Bash에서 위 검사를 통과했다. 테스트는 임시 폴더를 쓰며 sudo, NGINX, FFmpeg를 모의 함수로 대체한다. 설정 검증·백업·교체 실패 시 원본 유지, 정상 백업과 교체, 동일 파일 입력, 공백이 있는 경로, 출력 이름의 상위 경로 거부, 메뉴 종료를 확인한다. 실제 Linux 권한, 모듈 로딩, NGINX 설정 문법, 설치·삭제, 인코딩, OBS 송출과 VLC 재생은 검증하지 않았다.

## 격리된 Linux 실습 환경에서 사용하기

1. Bash, GNU coreutils, sudo, FFmpeg(libx264와 AAC), nginx-rtmp 모듈이 포함된 NGINX를 미리 준비한다. 원본처럼 기본 설정 경로가 `/etc/nginx/nginx.conf`이고 같은 디렉터리에 `mime.types`가 있는 환경을 가정한다. 동적 모듈 방식이면 배포판에 맞는 `load_module` 설정도 필요하다. OBS와 VLC는 실습할 경로에 따라 준비한다.
2. `configure.txt`에서 `/home/example/` 두 곳을 실습 계정의 홈으로 바꾼다. 예를 들어 홈이 `/home/demo`이면 `hls_path`는 `/home/demo/vod/`, HTTP `root`는 `/home/demo/`다. URL의 `/vod/`가 root에 붙는다. `mkdir -p -m 750 "$HOME/vod"`로 폴더를 만들고 작업 계정과 NGINX 워커에 필요한 상위 경로 탐색 및 파일 읽기 권한을 그룹이나 ACL로 부여한다. 실시간 HLS에는 워커 쓰기 권한도 필요하다.
3. **기존 설정 전체를 바꿔도 되는 전용 환경에서만** 템플릿을 검토하고 `bash livestream.sh --configure`를 실행한다. 기존 일반 파일이 필요하며 심볼릭 링크는 거부한다. 같은 폴더의 임시 파일에 복사하고 `nginx -t -c`로 검사한 뒤 기존 내용을 `nginx.conf.bak.*`에 백업하고 교체한다. 새 설정과 백업은 관리자 전용(600)이다. 백업 경로를 기록한다. 복구할 때는 백업을 다시 검증하고 기존 위치에 복사한 후 설정을 다시 읽힌다.
4. `bash livestream.sh`로 메뉴를 연다. 2번 하위 메뉴에서 1은 시작, 2는 설정 다시 읽기, 3은 중지, 4는 돌아가기다. 포트가 사용 중이면 먼저 해당 서비스와 설정을 확인한다.
5. OBS 사용자 지정 서버에 `rtmp://127.0.0.1/live` 또는 `rtmp://127.0.0.1/vod`를 넣고 키를 `test`로 설정한다. 파일 송출은 메뉴 3에서 소스 경로와 키까지 포함한 전체 RTMP 주소를 입력한다. 원본 영상 스트림을 복사하므로 H.264 등 호환 입력을 사용한다. 원본의 `-loop -1`은 일반 영상 파일의 무한 반복을 보장하지 않는다.
6. 파일 변환은 4번에서 계정명, 입력 경로, 확장자 없는 이름 `clip`을 입력한다. 결과는 `/home/<계정명>/vod/clip.m3u8`과 조각 파일들이다. 목표 조각 길이는 2초이며 키 프레임 간격에 따라 달라진다. VLC의 네트워크 스트림 열기에서 표의 주소를 사용한다. 6번은 메뉴만 종료한다.

인증·TLS가 없으므로 두 포트 모두 루프백에만 바인딩한다. 1번과 5번은 2020년의 설치·삭제 절차로, 확인 문구를 추가했지만 기존 패키지와 사용자 파일에 영향을 준다. 오래된 HTTP 다운로드, 고정되지 않은 소스 및 배포판 의존성이 있어 일반 시스템에서 실행하지 않는다.

## 이력과 변경 범위

[study의 livestreamingserver](https://github.com/simpson9241/study/tree/16742fe1826b91f7c90fc9e91f7c0b2f47c59d72/livestreamingserver)에서 2020년 8월 12일부터 9월 1일까지의 관련 커밋 54개를 루트로 옮겼다. 초기 `bash_files/` 분리 스크립트부터 최종 `livestream.sh`까지의 기록을 담았다.

- `main`은 원본 작성자 이름, 시각과 메시지를 보존한다. 개인 이메일은 GitHub 비공개 주소로, 홈 경로와 사설 IP는 예시 값으로 치환했다. 이력 재구성으로 커밋 ID가 바뀌었다.
- `refactor-original`은 기존 함수와 메뉴를 유지하면서 같은 파일로의 출력 리다이렉션과 777 권한 부여를 없앴다. 설정 적용을 설치와 별도로 실행할 수 있게 하고 설치 중 오류 처리, 빌드 경로 오타, 입력값 처리와 로컬 바인딩을 개선했다. 변경 내역은 `git diff main...refactor-original`로 확인할 수 있다.
