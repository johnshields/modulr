const guideFile = document.getElementById("installation");
const guideSource = location.protocol === "file:" ? guideFile.dataset.preview : guideFile.href;

document.getElementById("currentYear").textContent = new Date().getFullYear();

const views = document.querySelectorAll(".views button");
const preview = document.querySelector("#preview");
const appName = document.querySelector("header h1").textContent;
for (const button of views) {
  button.onclick = () => {
    for (const view of views) view.setAttribute("aria-pressed", view === button);
    preview.src = "../img/modulr-" + button.dataset.image + ".png";
    preview.alt = appName + " " + button.textContent;
    document.querySelector("#full").href = preview.src;
  };
}

async function loadGuide() {
  if (!window.markdownit) return;
  const response = await fetch(guideSource);
  if (!response.ok) return;
  const article = document.querySelector("article");
  const template = document.createElement("template");
  template.innerHTML = window.markdownit().render(await response.text());
  const title = template.content.querySelector("h1");
  if (title) title.id = guideFile.querySelector("span").id;
  for (const heading of template.content.querySelectorAll("h2, h3")) {
    heading.id = heading.textContent
      .toLowerCase()
      .replace(/[^\w -]/g, "")
      .replace(/ +/g, "-");
  }
  for (const image of template.content.querySelectorAll("img")) {
    image.src = new URL(image.getAttribute("src"), guideFile.href);
    image.loading = "lazy";
  }
  article.replaceChildren(template.content);
  document.getElementById(location.hash.slice(1))?.scrollIntoView();
}
loadGuide().catch(() => console.warn("Could not load the user guide."));
