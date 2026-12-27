import java.nio.file.*;

/** Starts the game server and keeps the areas named in a file ("x y" lines) loaded, as if players stood there. */
public class AreaLoader {
    public static void main(String[] args) throws Exception {
        Path file = Path.of(System.getProperty("area.file"));
        Thread thread = new Thread(() -> {
            while (true) {
                try {
                    Thread.sleep(1000);
                    if (!Files.exists(file)) continue;
                    Class<?> manager = Class.forName("zombie.core.ImportantAreaManager");
                    for (String line : Files.readAllLines(file)) {
                        String[] xy = line.trim().split(" ");
                        manager.getMethod("updateOrAdd", int.class, int.class).invoke(
                            manager.getMethod("getInstance").invoke(null),
                            Integer.parseInt(xy[0]), Integer.parseInt(xy[1]));
                    }
                } catch (Exception e) {
                    System.out.println("[AreaLoader] " + e);
                }
            }
        });
        thread.setDaemon(true);
        thread.start();
        Class.forName("zombie.network.GameServer").getMethod("main", String[].class).invoke(null, (Object) args);
    }
}
