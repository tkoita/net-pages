import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;

// 演習A：1人ずつ相手をするエコーサーバ（第3回の形）
//   届いた行に「ECHO 」を付けて返す。相手が切るまで、次の人の相手をしない。
//
//   javac -encoding UTF-8 OneServer.java
//   java OneServer
//
//   ★ 弱いところ：何も送らずにつないだままの客（黙る客）がいると、ほかの人は永久に待たされる。
//   資料の A-2 のとおり、目印（ここから・ここまで）の間に1行を足すと、5秒黙った客を切るようになる。
//   ログは System.err に出す。終わるときは Ctrl + C。
public class OneServer {
  public static void main(String[] args) throws IOException {
    try (ServerSocket ss = new ServerSocket(40001, 50, InetAddress.getLoopbackAddress())) {   // 自分のPCの中（127.0.0.1）からだけ受け付ける
      System.err.println("[OneServer] 40001 で待っています（1人ずつ相手をします）");
      while (true) {
        Socket s = ss.accept();
        System.err.println("[OneServer] つながった: " + s.getRemoteSocketAddress());
        // ★ A-2 ここから
        // ★ A-2 ここまで
        try (s) {
          BufferedReader in = new BufferedReader(
              new InputStreamReader(s.getInputStream(), StandardCharsets.UTF_8));
          Writer out = new OutputStreamWriter(s.getOutputStream(), StandardCharsets.UTF_8);
          String line;
          while ((line = in.readLine()) != null) {    // 相手が何か送るまで、ここで待つ
            out.write("ECHO " + line + "\n");
            out.flush();
          }
        } catch (SocketTimeoutException e) {
          System.err.println("[OneServer] 黙っていたので切りました");
        } catch (IOException e) {
          System.err.println("[OneServer] 切れました: " + e.getMessage());
        }
        System.err.println("[OneServer] 次の人の相手をします");
      }
    }
  }
}
