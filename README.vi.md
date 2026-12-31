# git-account

[English](README.md) | Tiếng Việt

Khoá account Git, GitHub, GitLab theo thư mục, mỗi công ty một profile, để không commit, push hay mở PR nhầm account. Hỗ trợ macOS và Linux, zsh và bash.

## Cài đặt

```bash
git clone https://github.com/TOMOSIA-VIETNAM/git-account.git
bash git-account/git-account.sh
```

Nhập thư mục chứa các repo của công ty. Script tự đọc phần còn lại từ các repo đó và chỉ hỏi những gì không đoán được:

```
Folder with this company's repositories (e.g. ~/Projects/acme): ~/Projects/acme
Looking at the repositories in ~/Projects/acme...
Repositories found: 12

Which GitHub account do you use for this company?
  1) minh-acme
  2) minh-personal
  3) Another account (log in)
Choose: 1

  Folder : ~/Projects/acme
  GitHub : minh-acme   (org: Acme-Inc)
  Commit : Minh Tang <minh@example.com>
  Profile: acme

Save? (y = yes, n = cancel, e = edit) [y]:
```

Sau đó mở terminal mới. Script tự lưu thành lệnh `gac` nên có thể xoá thư mục vừa clone. Thêm công ty khác thì chạy `gac add`.

Cần `git` (2.36 trở lên để nhận diện theo remote), `gh` 2.40 trở lên cho GitHub, `glab` cho GitLab.

## Tự chạy hằng ngày

| Khi bạn | `gac` tự làm |
|---|---|
| `git clone` | Ghi tên và email của profile vào config local của repo |
| `git commit` | Dùng tên và email của profile |
| `git push` | Dùng đúng token (HTTPS) hoặc SSH key đã khai báo |
| `gh`, `glab` | Dùng đúng account; chưa đăng nhập thì dừng, không lấy account khác |

Thứ tự ưu tiên khi chọn danh tính: config local của repo, org/group trên remote, thư mục sâu nhất, config global.

## Lệnh

| Lệnh | Việc |
|---|---|
| `gac add [thư mục]` | Cài cho thư mục của một công ty |
| `gac check [profile]` | Kiểm tra đang dùng đúng account chưa, kèm cách sửa |
| `gac login <profile>` | Đăng nhập lại, hoặc sửa SSH key |
| `gac edit <profile>` | Sửa profile |
| `gac list` | Liệt kê các profile |
| `gac remove <profile>` | Gỡ một profile (`--all` để gỡ toàn bộ) |
| `gac update` | Lấy bản mới nhất |
| `gac repair` | Cài lại với các thiết lập đã lưu |

## Dữ liệu trên máy

Mọi thứ nằm trong `~/.git-work-account/`, một dòng trong file cấu hình shell và vài mục trong `~/.gitconfig` (bản gốc lưu ở `~/.gitconfig.before-work-account`). Token GitHub vẫn do `gh` giữ. Token GitLab do `glab` lưu dạng file trong `~/.git-work-account/glab/`, chỉ user của bạn đọc được. Script không gửi dữ liệu của bạn đi nơi khác; `gac add`, `check` và `login` chỉ hỏi GitHub/GitLab xem đang dùng account nào. Nếu chọn dùng lại đăng nhập `glab` có sẵn, token được chép vào profile.

## Giới hạn

- Một commit chỉ mang một danh tính. Repo có cả remote GitHub lẫn GitLab không thể commit bằng hai account khác nhau, hãy clone thành hai bản.
- Việc chọn account cho `gh` và `glab` là hàm shell, chỉ áp dụng khi gõ lệnh trong zsh hoặc bash. Script, Makefile và công cụ gọi thẳng `gh`, `glab` vẫn dùng account mặc định. `git commit` và `git push` không bị giới hạn này.
- Profile có SSH key sẽ bỏ qua `~/.ssh/config` với các máy chủ của công ty đó, vì key khai ở đó có thể thuộc account khác. `Host` alias và các máy chủ khác vẫn dùng file này. Nếu máy chủ của công ty cần `ProxyJump`, hãy để trống SSH key.
- Repo tạo bằng `git init` giữ hook `post-checkout` của `gac`. Nếu `git lfs install` báo trùng hook, xoá `.git/hooks/post-checkout` rồi chạy lại.

## Phát triển

Chạy `tests/run.sh /bin/zsh` và `tests/run.sh /bin/bash`; test dùng HOME tạm và lệnh giả, không chạm tới tài khoản thật. Mỗi lần phát hành, tăng `VERSION` ở đầu `git-account.sh`.
