import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;

// 演習B：public フォルダの中のファイルだけを見せる「つもり」のファイルサーバ
//   GET ファイル名  → ファイルの中身を返し、最後に END の1行
//   ないとき        → ERR NOT_FOUND
//
//   javac -encoding UTF-8 FileServer.java
//   java FileServer
//
//   ★ 弱いところ：受け取った名前をそのままつなぐので、GET ../secret.txt で public の外が読める。
//   資料の B-2 のとおり、目印の付いた1行を消して5行を貼ると、public の外を指す名前を断るようになる。
//   ログは System.err に出す。終わるときは Ctrl + C。
public class FileServer {
  static final Path BASE = Paths.get("public").toAbsolutePath().normalize();   // 見せてよいフォルダ

  public static void main(String[] args) throws IOException {
    try (ServerSocket ss = new ServerSocket(40001, 50, InetAddress.getLoopbackAddress())) {   // 自分のPCの中（127.0.0.1）からだけ受け付ける
      System.err.println("[FileServer] 40001 で待っています。見せるフォルダ: " + BASE);
      while (true) {
        Socket s = ss.accept();
        new Thread(() -> handle(s)).start();
      }
    }
  }

  static void handle(Socket s) {
    try (s) {
      BufferedReader in = new BufferedReader(
          new InputStreamReader(s.getInputStream(), StandardCharsets.UTF_8));
      Writer out = new OutputStreamWriter(s.getOutputStream(), StandardCharsets.UTF_8);
      String line;
      while ((line = in.readLine()) != null) {
        if (!line.startsWith("GET ")) {
          send(out, "ERR USAGE GET <file>");
          continue;
        }
        String name = line.substring(4);
        System.err.println("[FileServer] 頼まれた名前: " + name);
        // ★ B-2 ここから
        Path p = BASE.resolve(name);                    // ★ B-2 で消す行（public の後ろに、名前をそのままつなぐ）
        // ★ B-2 ここまで
        if (!Files.isRegularFile(p)) {
          send(out, "ERR NOT_FOUND");
          continue;
        }
        send(out, Files.readString(p, StandardCharsets.UTF_8).strip());
        send(out, "END");
      }
    } catch (IOException e) {
      System.err.println("[FileServer] 切れました: " + e.getMessage());
    }
  }

  static void send(Writer out, String text) throws IOException {
    out.write(text + "\n");
    out.flush();
  }
}
