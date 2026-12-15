package snowball

import java.io.File
import java.net.URLClassLoader
import java.nio.file.Files
import javax.tools.ToolProvider
import kotlin.test.Test
import kotlin.test.assertEquals
import org.tartarus.snowball.SnowballStemmer
import org.tartarus.snowball.ext.englishStemmer
import org.tartarus.snowball.ext.frenchStemmer
import org.tartarus.snowball.ext.germanStemmer
import org.tartarus.snowball.ext.italianStemmer
import org.tartarus.snowball.ext.portugueseStemmer
import org.tartarus.snowball.ext.russianStemmer
import org.tartarus.snowball.ext.spanishStemmer

/**
 * The Kotlin stemmers (translated by scripts/snowball_to_kotlin.py) against the Android
 * app's Java stemmers, which this test compiles from app/src/main/java on the fly. Every
 * word of FlowNeuro's frequency lists, plus their prefixes, must stem the same way.
 */
class SnowballTests {
    private val repo = File(System.getProperty("user.dir")).resolve("../..").canonicalFile
    private val javaStemmers: ClassLoader by lazy {
        val sources = repo.resolve("app/src/main/java/org/tartarus/snowball").walkTopDown().filter { it.extension == "java" }.toList()
        val out = Files.createTempDirectory("snowball").toFile()
        val compiler = ToolProvider.getSystemJavaCompiler() ?: error("needs a JDK, not a JRE")
        val status = compiler.run(null, null, null, "-d", out.path, *sources.map { it.path }.toTypedArray())
        check(status == 0) { "the Java stemmers didn't compile" }
        URLClassLoader(arrayOf(out.toURI().toURL()), null)
    }

    private fun javaStem(language: String, words: List<String>): List<String> {
        val stemmer = javaStemmers.loadClass("org.tartarus.snowball.ext.${language}Stemmer").getDeclaredConstructor().newInstance()
        val set = stemmer.javaClass.getMethod("setCurrent", String::class.java)
        val stem = stemmer.javaClass.getMethod("stem")
        val get = stemmer.javaClass.getMethod("getCurrent")
        return words.map {
            set.invoke(stemmer, it)
            stem.invoke(stemmer)
            get.invoke(stemmer) as String
        }
    }

    private fun check(language: String, code: String, stemmer: SnowballStemmer) {
        val listed = repo.resolve("app/src/main/resources/neuro/freq/$code.txt").readLines()
            .mapNotNull { line -> line.substringBefore(' ').takeIf { it.isNotBlank() && !it.startsWith("#") } }
        // Prefixes reach the rarer suffix rules that whole words skip.
        val words = (listed + listed.flatMap { word -> (3 until word.length).map { word.substring(0, it) } }).distinct()
        val expected = javaStem(language, words)
        val actual = words.map {
            stemmer.current = it
            stemmer.stem()
            stemmer.current
        }
        val wrong = words.indices.filter { expected[it] != actual[it] }.take(10).map { "${words[it]}: java=${expected[it]} kotlin=${actual[it]}" }
        assertEquals(emptyList(), wrong, "$language (${words.size} words)")
    }

    @Test fun english() = check("english", "en", englishStemmer())

    @Test fun spanish() = check("spanish", "es", spanishStemmer())

    @Test fun portuguese() = check("portuguese", "pt", portugueseStemmer())

    @Test fun french() = check("french", "fr", frenchStemmer())

    @Test fun german() = check("german", "de", germanStemmer())

    @Test fun italian() = check("italian", "it", italianStemmer())

    @Test fun russian() = check("russian", "ru", russianStemmer())
}
