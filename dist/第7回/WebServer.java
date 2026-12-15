import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;

// 第7回：ブラウザに返事を返す Web サーバ（ネットワーク応用）
//   第6回では HttpGet で「読む側」でした。今日は、ブラウザに「返す側」です。
//
//   ターミナル1 で、コンパイルして起動（javac が失敗したら起動しない）：
//     javac -encoding UTF-8 WebServer.java; if ($?) { java WebServer }
//   ブラウザで http://localhost:40002/hello を開く（40002 ＝ NetViz を通す）
//
//   書き換える所は、目印の「ここから」と「ここまで」の間だけです（問1〜問4。資料のとおりに貼る）。
//   ログは System.err に出す。System.out には何も出さない。終わるときは Ctrl + C。
public class WebServer {
  static final Path WWW = Paths.get("www").toAbsolutePath().normalize();   // 見せてよいフォルダ

  public static void main(String[] args) throws IOException {
    try (ServerSocket ss = new ServerSocket(40001, 50, InetAddress.getLoopbackAddress())) {   // 自分のPCの中（127.0.0.1）からだけ受け付ける
      System.err.println("[WebServer] 40001 で待っています。ブラウザで http://localhost:40002/hello を開く（NetViz を通す）");
      while (true) {
        Socket s = ss.accept();
        new Thread(() -> handle(s)).start();         // 1人に1本のスレッド（第4回）
      }
    }
  }

  // 1本の接続の相手をする：1行目とヘッダを読んで、返事を1つ返して、閉じる
  static void handle(Socket s) {
    try (s) {
      s.setSoTimeout(5000);                          // 5秒なにも届かなければ切る（特別回の演習A）
      InputStream in = s.getInputStream();
      OutputStream out = s.getOutputStream();
      String first = readLine(in);                   // 1行目。例：GET /hello HTTP/1.1
      if (first == null) return;
      String line;
      while ((line = readLine(in)) != null && !line.isEmpty()) { }   // ヘッダは空行まで読み飛ばす
      System.err.println("[WebServer] 頼まれた: " + first);

      String[] part = first.split(" ");              // GET ／ /hello ／ HTTP/1.1 の3つに分ける
      if (part.length != 3) {
        respond(out, 400, "Bad Request", "text/plain; charset=UTF-8", bytes("400 Bad Request"));
        return;
      }
      String path = part[1];
      boolean plain = path.endsWith("?plain");       // 実験用：最後に ?plain を付けると、種類をわざと text/plain にする（問3）
      if (plain) path = path.substring(0, path.length() - "?plain".length());

      // ★ 問2 ここから
      if (path.equals("/jp")) { respondCountingChars(out, "こんにちは、ネットワーク応用"); return; }   // ★ 問2 で消す行（長さを文字数で数える、まちがった返し方）
      // ★ 問2 ここまで

      if (path.equals("/hello")) {
        respond(out, 200, "OK", "text/plain; charset=UTF-8", bytes("hello! これは、あなたの WebServer からの返事です"));
        return;
      }

      // ★ 問3 ここから
      respond(out, 200, "OK", "text/plain; charset=UTF-8", bytes("頼まれたのは " + path + "（ファイルは、まだ返しません）"));   // ★ 問3 で消す行
      // ★ 問3 ここまで
    } catch (IOException e) {
      System.err.println("[WebServer] 切れました: " + e.getMessage());
    }
  }

  // 返事を1つ書く：1行目（ステータス行）→ ヘッダの行 → 空行 → 本文
  static void respond(OutputStream out, int code, String reason, String type, byte[] body) throws IOException {
    // ★ 問1 ここから
    // ★ 問1 ここまで
  }

  // 問2 の「まちがった見本」：Content-Length を、バイト数ではなく文字数で書いてしまう
  static void respondCountingChars(OutputStream out, String text) throws IOException {
    byte[] body = bytes(text);
    System.err.println("[WebServer] /jp：文字数 " + text.length() + " を Content-Length にする（本当は " + body.length + " バイト）");
    String head = "HTTP/1.1 200 OK\r\n"
                + "Content-Type: text/plain; charset=UTF-8\r\n"
                + "Content-Length: " + text.length() + "\r\n"     // ← まちがい：文字数
                + "Connection: close\r\n"
                + "\r\n";
    out.write(head.getBytes(StandardCharsets.UTF_8));
    out.write(body);
    out.flush();
  }

  // ファイル名の最後（拡張子）から、中身の種類（Content-Type）を決める
  static String typeOf(Path f) {
    String n = f.getFileName().toString().toLowerCase();
    if (n.endsWith(".html")) return "text/html; charset=UTF-8";
    if (n.endsWith(".txt"))  return "text/plain; charset=UTF-8";
    if (n.endsWith(".png"))  return "image/png";
    if (n.endsWith(".css"))  return "text/css; charset=UTF-8";
    return "application/octet-stream";               // 分からないものは「ただのバイト列」
  }

  static byte[] bytes(String text) {
    return text.getBytes(StandardCharsets.UTF_8);
  }

  // 1行を、1バイトずつ読む（\n まで。行末の \r は取る）。BufferedReader は使わない（第6回と同じ）
  static String readLine(InputStream in) throws IOException {
    ByteArrayOutputStream b = new ByteArrayOutputStream();
    int c;
    while ((c = in.read()) != -1 && c != '\n') b.write(c);
    if (c == -1 && b.size() == 0) return null;
    String s = b.toString(StandardCharsets.UTF_8);
    return s.endsWith("\r") ? s.substring(0, s.length() - 1) : s;
  }
}
