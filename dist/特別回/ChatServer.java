import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.*;

// 演習C：名前を名乗って入るチャットサーバ
//   最初に NAME 名前 を送ると入れる。そのあと送った行は、全員に [名前] 付きで届く。
//
//   javac -encoding UTF-8 ChatServer.java
//   java ChatServer
//
//   ★ 弱いところ：名乗った名前をそのまま信じるので、誰でも NAME sensei で先生になれる。
//   資料の C-2 のとおり、目印の付いた1行を入れ替えると、パスワードが合う人だけ入れるようになる（NAME 名前 パスワード）。
//   資料の課題の問1 のとおり、2か所の目印の間に貼ると、3回まちがえた人を切るようになる。
//   入力は半角英数字で（サーバが返す文字も英数字だけにしてある）。ログは System.err に出す。終わるときは Ctrl + C。
public class ChatServer {
  // 名前とパスワード（この演習のための見本。本物のサーバは、パスワードをそのまま書いておかない）
  static final Map<String, String> USERS = Map.of(
      "sensei", "s3cret",
      "taro", "1234",
      "hanako", "abcd");
  static final List<Writer> members = new ArrayList<>();   // いま入っている人への出口

  public static void main(String[] args) throws IOException {
    try (ServerSocket ss = new ServerSocket(40001, 50, InetAddress.getLoopbackAddress())) {   // 自分のPCの中（127.0.0.1）からだけ受け付ける
      System.err.println("[ChatServer] 40001 で待っています");
      while (true) {
        Socket s = ss.accept();
        new Thread(() -> handle(s)).start();
      }
    }
  }

  static void handle(Socket s) {
    Writer out = null;
    try (s) {
      BufferedReader in = new BufferedReader(
          new InputStreamReader(s.getInputStream(), StandardCharsets.UTF_8));
      out = new OutputStreamWriter(s.getOutputStream(), StandardCharsets.UTF_8);
      send(out, "HELLO send NAME first");

      // ---- 入る：NAME の行が通るまで聞き直す ----
      String name = null;
      // ★ 課題① ここから
      // ★ 課題① ここまで
      String line;
      while ((line = in.readLine()) != null) {
        String[] p = line.split(" ");
        // ★ C-2 ここから
        if (p.length >= 2 && p[0].equals("NAME")) {   // ★ C-2 で消す行（名乗った名前を、そのまま信じる）
        // ★ C-2 ここまで
          name = p[1];
          break;
        }
        send(out, "NG");
        // ★ 課題② ここから
        // ★ 課題② ここまで
      }
      if (name == null) return;                 // 入る前に切れた
      send(out, "OK " + name);
      synchronized (members) { members.add(out); }
      broadcast("* " + name + " joined");

      // ---- 話す：届いた行を、全員に配る ----
      while ((line = in.readLine()) != null) {
        broadcast("[" + name + "] " + line);
      }
    } catch (IOException e) {
      System.err.println("[ChatServer] 切れました: " + e.getMessage());
    } finally {
      if (out != null) synchronized (members) { members.remove(out); }
    }
  }

  static void broadcast(String text) {
    System.err.println("[ChatServer] " + text);
    synchronized (members) {
      for (Writer w : members) {
        try { send(w, text); } catch (IOException e) { /* 切れた人は飛ばす */ }
      }
    }
  }

  static void send(Writer out, String text) throws IOException {
    synchronized (out) {
      out.write(text + "\n");
      out.flush();
    }
  }
}
