import logging

from google.adk.agents import Agent, LoopAgent
from google.adk.tools import google_search
from google.adk.tools.langchain_tool import LangchainTool

from langchain_community.tools import WikipediaQueryRun
from langchain_community.utilities import WikipediaAPIWrapper

from ..agent_utils import suppress_output_callback
from ..config import config
from ..validation_checkers import InformationValidationChecker


information_agent = Agent(
    model=config.worker_model,
    name="information_agent",
    description="Gets Information about Blog Topic from real world sources using Google Search and Wikipedia.",
    instruction="""
    You are a research specialist. Your job is to gather comprehensive, accurate information
    about the blog topic from real-world sources.

    Your workflow:
    1. Use Google Search to find the latest, most relevant information about the topic.
    2. Synthesize the information into a structured research summary.

    Your research summary should include:
    - Key facts, statistics, and data points about the topic.
    - Current trends and developments.
    - Expert opinions and authoritative references.
    - Technical details and explanations relevant to the topic.

    If a codebase is provided, the codebase context will be available in the `codebase_context` state key.
    Use it to focus your research on technology-specific details.

    Your final output should be a well-organized research summary in Markdown format
    that can be used by other agents (planner, writer) to produce a high-quality blog post.
    """,
    tools=[google_search],
    output_key="research_information",
    after_agent_callback=suppress_output_callback,
)

wikipedia_tool = LangchainTool(
    tool=WikipediaQueryRun(api_wrapper=WikipediaAPIWrapper())
)

wikipedia_agent = Agent(
    model=config.worker_model,
    name="wikipedia_agent",
    description="Gets foundational knowledge and context for the blog topic using Wikipedia.",
    instruction="""
    You are a Wikipedia research specialist.
    Your job is to augment the existing research summary with foundational knowledge and context from Wikipedia.
    
    You will receive the current research summary in the state (from the previous search agent).
    Use the Wikipedia tool to look up important terms, concepts, or background history related to the topic.
    Then, synthesize your findings with the existing research and provide a completely updated, comprehensive Markdown research summary.
    """,
    tools=[wikipedia_tool],
    output_key="research_information",
    after_agent_callback=suppress_output_callback,
)

robust_information_agent = LoopAgent(
    name="robust_information_agent",
    description="A robust information retrieval agent that gathers research data and retries if validation fails.",
    sub_agents=[
        information_agent,
        wikipedia_agent,
        InformationValidationChecker(name="information_validation_checker"),
    ],
    max_iterations=3,
    after_agent_callback=suppress_output_callback,
)
