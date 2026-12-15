import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;

// 第7回：HTTP の GET を1回送って、返事を読むクライアント（第6回の HttpGet を仕上げたもの。今日は道具として使う）
//   ブラウザは、アドレスに .. があると、送る前に自分で計算して消してしまいます。
//   HttpGet は、打ったパスを1文字も変えずに送ります（問4 で使う）。
//
//   javac -encoding UTF-8 HttpGet.java
//   java HttpGet localhost 40002 /hello     … NetViz を通す（画面で見える）
//
//   出力は4行：STATUS= ／ CLEN=（Content-Length の値）／ BODYBYTES=（読めた本文のバイト数）／ BODY=
//   つながらないときは1行：ERROR=REFUSED
public class HttpGet {
  public static void main(String[] args) {
    if (args.length < 3) {
      System.out.println("使い方: java HttpGet <ホスト> <ポート番号> <パス>");
      return;
    }
    String host = args[0];
    int port = Integer.parseInt(args[1]);
    String path = args[2];

    try (Socket s = new Socket()) {
      s.connect(new InetSocketAddress(host, port), 2000);
      s.setSoTimeout(3000);                         // read で3秒待って来なければ、例外にする

      // ---- 送る：リクエスト。行の終わりは \r\n、最後に空行（\r\n だけの行） ----
      String req = "GET " + path + " HTTP/1.1\r\n"
                 + "Host: " + host + "\r\n"
                 + "Connection: close\r\n"
                 + "\r\n";
      OutputStream out = s.getOutputStream();
      out.write(req.getBytes(StandardCharsets.UTF_8));
      out.flush();

      // ---- 読む：1行目（ステータス行）と、ヘッダの行。空行が来たら終わり ----
      InputStream in = s.getInputStream();
      String status = readLine(in);                 // 例：HTTP/1.1 200 OK
      int clen = -1;
      String line;
      while ((line = readLine(in)) != null && !line.isEmpty()) {
        if (line.toLowerCase().startsWith("content-length:")) {
          clen = Integer.parseInt(line.substring(15).trim());
        }
      }

      // ---- 読む：本文 ----
      byte[] body = in.readNBytes(clen);            // clen バイトそろうまで読む

      System.out.println("STATUS=" + status.split(" ")[1]);
      System.out.println("CLEN=" + clen);
      System.out.println("BODYBYTES=" + body.length);
      System.out.println("BODY=" + new String(body, StandardCharsets.UTF_8).replace("\n", "\\n"));
    } catch (ConnectException e) {
      System.out.println("ERROR=REFUSED");
    } catch (SocketTimeoutException e) {
      System.out.println("ERROR=TIMEOUT");
    } catch (IOException e) {
      System.out.println("ERROR=" + e.getMessage());
    }
  }

  // 1行を、1バイトずつ読む（\n まで。行末の \r は取る）。BufferedReader は使わない
  //   （BufferedReader は本文まで先に読み込んでしまい、本文のバイト数が数えられなくなるため）
  static String readLine(InputStream in) throws IOException {
    ByteArrayOutputStream b = new ByteArrayOutputStream();
    int c;
    while ((c = in.read()) != -1 && c != '\n') b.write(c);
    if (c == -1 && b.size() == 0) return null;
    String s = b.toString(StandardCharsets.UTF_8);
    return s.endsWith("\r") ? s.substring(0, s.length() - 1) : s;
  }
}
